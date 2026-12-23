// The reference's XMB strip and submenu styles are driven by the live host catalog.
const categories = [
    ['Home', 'homeMenu', 'user'], ['Settings', 'settings', 'settings'],
    ['Photos', 'messages', 'photo'], ['Music', 'music', 'music'],
    ['Video', 'videos', 'video'], ['Games', 'games', 'games'],
];
const strip = document.querySelector('.xmb-main');
const list = document.querySelector('.xmb-contents');
const launch = document.getElementById('launch');
const video = document.getElementById('vid');
let category = 5, index = 0, model, rows = [], opening = false, booted = false, menuMode;
// In a game's menu each group of rows is one category: Game (return, quit),
// then the host's settings groups (Graphics, Controls, ...) in the order sent.
const menuStyle = { Game: ['games', 'games'], Graphics: ['settings', 'display'] };
function menuCategories() {
    const groups = [];
    model.items.forEach(item => { const g = item.group || 'Game'; if (!groups.includes(g)) groups.push(g); });
    return groups.map(g => [g, ...(menuStyle[g] || ['settings', 'settings'])]);
}
function shownCategories() { return model.menu ? menuCategories() : categories; }
function image(name) {
    const el = document.createElement('img');
    el.src = 'images/' + name + '.png'; el.alt = '';
    return el;
}
function label(tag, text) { const node = document.createElement(tag); node.textContent = text; return node; }
function selectCategory(i) {
    category = Math.min(shownCategories().length-1, Math.max(0,i)); index=0; draw();
}
function activate(item) {
    if (!item || !item.enabled || model.busy || opening) return;
    function send() { window.webkit.messageHandlers.launcher.postMessage(item.id); }
    if (item.playable && !model.reduced) {
        opening = true; launch.textContent = item.title; launch.hidden = false;
        setTimeout(() => { send(); launch.hidden = true; opening = false; },450);
    } else send();
}
function draw() {
    const entries = shownCategories();
    if (menuMode !== model.menu) { menuMode = model.menu; category = model.menu ? 0 : 5; index = 0; }
    category = Math.min(category, entries.length - 1);
    const name = entries[category][0];
    entries.forEach(([title,cls,icon],i) => {
        const button = strip.children[i] || document.createElement('button');
        button.replaceChildren();
        button.style.setProperty('--offset', i - category);
        button.className = 'xmb-title ' + cls + (i === category ? ' active' : '');
        button.setAttribute('aria-label',title); button.setAttribute('aria-pressed',String(i === category));
        button.append(image(icon)); const text = label('p',title); text.className = 'titletext'; button.append(text);
        button.onclick = () => selectCategory(i);
        if (!button.parentElement) strip.append(button);
    });
    while (strip.children.length > entries.length) strip.lastElementChild.remove();
    if (model.menu) rows = model.items.filter(s => (s.group || 'Game') === name);
    else if (name === 'Games') rows = model.items.filter(s => s.group === 'Game');
    else if (name === 'Settings') rows = model.items.filter(s => s.group !== 'Game');
    else if (name === 'Home') rows = [{title:'NFS PS3 Recomps',detail:model.version+' ('+model.build+')'}];
    else rows = [{title:'No '+name.toLowerCase()+' in this library'}];
    index = Math.min(Math.max(index,0), Math.max(rows.length-1,0));
    list.replaceChildren();
    rows.forEach((item,i) => {
        const button = document.createElement('button');
        button.className = 'submenu' + (i === index ? ' selected' : '');
        button.setAttribute('aria-label',item.title);
        button.setAttribute('aria-disabled',String(!item.enabled || model.busy));
        const icon = name === 'Settings' ? 'display' : entries[category][2];
        button.append(image(icon)); const text = document.createElement('div');
        text.append(label('p',item.title));
        if (item.detail) text.append(label('small',item.detail));
        button.append(text); button.onclick = () => { index=i; draw(); activate(item); };
        list.append(button);
    });
    const selected = list.children[index];
    if (selected) {
        if (selected.offsetTop < list.scrollTop) list.scrollTop = selected.offsetTop;
        else if (selected.offsetTop + selected.offsetHeight > list.scrollTop + list.clientHeight)
            list.scrollTop = selected.offsetTop + selected.offsetHeight - list.clientHeight;
    }
    document.querySelector('#status').textContent = [model.menu ? model.title : '',model.message].filter(Boolean).join(' · ');
}
function move(key) {
    if (!model || model.busy || opening) return;
    if (key === 'ArrowRight') selectCategory(category+1);
    else if (key === 'ArrowLeft') selectCategory(category-1);
    else if (key === 'ArrowDown' || key === 'ArrowUp') { index += key === 'ArrowDown' ? 1 : -1; draw(); }
    else if (key === 'Enter') activate(rows[index]);
    else if (key === 'Escape' && model.menu)
        activate(model.items.find(s => s.id === 'resume') || model.items.find(s => (s.group || 'Game') === 'Game'));
}
window.addEventListener('keydown', e => {
    if (['ArrowRight','ArrowLeft','ArrowDown','ArrowUp','Enter','Escape'].includes(e.key)) {e.preventDefault(); move(e.key);}
});
let touchStart;
strip.addEventListener('touchstart', event => { touchStart = event.touches[0].clientX; }, {passive:true});
strip.addEventListener('touchend', event => {
    const delta = event.changedTouches[0].clientX - touchStart;
    if (Math.abs(delta) > 36) { event.preventDefault(); selectCategory(category + (delta < 0 ? 1 : -1)); }
}, {passive:false});
window.launcherPad = move;
window.launcherUpdate = next => {
    model=next;
    if (model.reduced || model.busy) video.pause(); else video.play().catch(() => {});
    draw();
    if (!booted && model.boot && !model.menu) {
        launch.textContent='PlayStation 3'; launch.hidden=false;
        setTimeout(() => launch.hidden=true,900);
    }
    booted=true;
};
function clock() {
    const date=new Date();
    document.getElementById('date').textContent=date.toLocaleDateString(undefined,{day:'numeric',month:'numeric'})+'   '+date.toLocaleTimeString(undefined,{hour:'2-digit',minute:'2-digit'});
}
clock(); setInterval(clock,1000);
window.webkit.messageHandlers.launcher.postMessage({ready:true});
