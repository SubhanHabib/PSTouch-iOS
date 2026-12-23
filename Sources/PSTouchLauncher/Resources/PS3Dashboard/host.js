// The reference's XMB strip and submenu styles are driven by the live host catalog.
// The cursor stays still, as on a PS3: the strip and the list move under it.
const categories = [
    ['Home', 'homeMenu', 'user'], ['Settings', 'settings', 'settings'],
    ['Photos', 'messages', 'photo'], ['Music', 'music', 'music'],
    ['Video', 'videos', 'video'], ['Games', 'games', 'games'],
];
const strip = document.querySelector('.xmb-main');
const list = document.querySelector('.xmb-contents');
const panel = document.getElementById('options');
const launch = document.getElementById('launch');
const video = document.getElementById('vid');
const post = message => window.webkit.messageHandlers.launcher.postMessage(message);
let category = 5, index = 0, model, rows = [], shown = '', opening = false, booted = false, menuMode;
let steering = 0;          // while the page itself scrolls the list, scroll events do not move the cursor
const places = {};         // the row last chosen in each category
let options = null;        // the open side panel: {id, title, rows, index}

/* ---- what goes where ---- */

const menuStyle = { Game: ['games', 'games'], Graphics: ['settings', 'display'], Controls: ['settings', 'games'] };
const groupOf = item => item.group || 'Game';
const isStorage = item => groupOf(item) === 'Storage';
const isControl = item => groupOf(item) === 'Controls' || /touch|steer|controller/i.test(item.id);
const isSync = item => item.id === 'sync-saves';

// In a game's menu each group of rows is one category: Game (return, quit),
// then the host's settings groups (Graphics, Controls, ...) in the order sent.
function shownCategories() {
    if (!model.menu) return categories;
    const groups = [];
    model.items.forEach(item => { if (!groups.includes(groupOf(item))) groups.push(groupOf(item)); });
    return groups.map(g => [g, ...(menuStyle[g] || ['settings', 'settings'])]);
}
// Games holds everything about games and saves; Settings only what changes how a game looks and plays.
function rowsFor(name) {
    const items = model.items;
    if (model.menu) {
        const found = items.filter(s => groupOf(s) === name);
        return [...found.filter(s => s.id === 'resume'), ...found.filter(s => s.id !== 'resume' && s.id !== 'quit'),
                ...found.filter(s => s.id === 'quit')];
    }
    if (name === 'Games') {
        const stored = items.filter(isStorage);
        const found = [...items.filter(s => groupOf(s) === 'Game'), ...items.filter(isSync)];
        if (stored.length) {
            const free = stored.find(s => /free$/.test(s.id));
            found.push({ id: 'manage-games', title: 'Manage games', detail: free ? free.detail : '', enabled: true, icon: 'display',
                         open: stored });
        }
        return found;
    }
    if (name === 'Settings') {
        const found = items.filter(s => groupOf(s) !== 'Game' && !isStorage(s) && !isSync(s));
        return [...found.filter(s => !isControl(s)), ...found.filter(isControl)];
    }
    if (name === 'Home') return [{ title: 'NFS PS3 Recomps', detail: model.version + ' (' + model.build + ')', enabled: true }];
    return [{ title: 'No ' + name.toLowerCase() + ' in this library', enabled: true }];
}
function iconFor(item, name, fallback) {
    if (item.icon) return item.icon;
    if (name === 'Games' || name === 'Game') return isSync(item) ? 'update' : 'games';
    if (name === 'Settings') return isControl(item) ? 'games' : 'display';
    return fallback;
}

/* ---- drawing ---- */

function image(name) {
    const el = document.createElement('img');
    el.src = 'images/' + name + '.png'; el.alt = ''; el.draggable = false;
    return el;
}
function label(tag, text) { const node = document.createElement(tag); node.textContent = text; return node; }
const nameOf = item => item.playable ? item.title.replace(/^Play /, '') : item.title;
const offsetOf = row => row.offsetTop - list.firstElementChild.offsetTop;

function fadeIn(node, x) {
    if (!node.animate) return;
    const from = { opacity: 0 };
    if (x && !model.reduced) from.transform = 'translateX(' + x + 'px)';
    node.animate([from, { opacity: 1, transform: 'none' }], { duration: model.reduced ? 160 : 260, easing: 'cubic-bezier(.2,.8,.2,1)' });
}
function drawStrip(entries) {
    entries.forEach(([title, cls, icon], i) => {
        let button = strip.children[i];
        if (!button) { button = document.createElement('button'); strip.append(button); }
        if (button.dataset.key !== title + icon) {
            button.dataset.key = title + icon;
            const text = label('p', title); text.className = 'titletext';
            button.replaceChildren(image(icon), text);
            button.setAttribute('aria-label', title);
        }
        button.style.setProperty('--offset', i - category);
        button.className = 'xmb-title ' + cls + (i === category ? ' active' : '');
        button.setAttribute('aria-pressed', String(i === category));
        button.onclick = () => selectCategory(i);
    });
    while (strip.children.length > entries.length) strip.lastElementChild.remove();
}
function drawRows(entry, moved) {
    const [name, , icon] = entry;
    rows = rowsFor(name);
    const now = JSON.stringify([name, model.menu, model.busy, rows]);
    if (now === shown) return;
    shown = now;
    index = Math.min(Math.max(index, 0), Math.max(rows.length - 1, 0));
    const nodes = rows.map((item, i) => {
        const button = document.createElement('button');
        button.className = 'submenu';
        button.setAttribute('aria-disabled', String(!item.enabled || model.busy));
        const text = document.createElement('div');
        text.append(label('p', nameOf(item)));
        if (item.detail) text.append(label('small', item.detail));
        button.append(image(iconFor(item, name, icon)), text);
        button.onclick = () => { select(i, true); activate(rows[i]); };
        return button;
    });
    list.replaceChildren(...nodes);
    fit();
    select(index, false);
    if (moved) nodes.forEach(node => fadeIn(node, moved * 60));
}
// Room under the last row, so that every row can come up to the cursor.
function fit() {
    const last = list.lastElementChild;
    if (!last) return;
    const top = parseFloat(getComputedStyle(list).paddingTop);
    list.style.setProperty('--tail', Math.max(0, list.clientHeight - top - last.offsetHeight) + 'px');
}
function select(i, smooth) {
    index = Math.min(Math.max(i, 0), Math.max(rows.length - 1, 0));
    mark();
    const row = list.children[index];
    if (!row) return;
    clearTimeout(steering);
    steering = setTimeout(() => steering = 0, smooth ? 450 : 60);
    list.scrollTo({ top: offsetOf(row), behavior: smooth && !model.reduced ? 'smooth' : 'instant' });
}
function mark() {
    places[shownCategories()[category][0]] = index;
    [...list.children].forEach((row, i) => {
        row.classList.toggle('selected', i === index);
        row.classList.toggle('passed', i < index);
        if (i === index) row.setAttribute('aria-current', 'true'); else row.removeAttribute('aria-current');
    });
}
function draw(moved) {
    const entries = shownCategories();
    if (menuMode !== model.menu) { menuMode = model.menu; category = model.menu ? 0 : 5; index = 0; closeOptions(); }
    category = Math.min(category, entries.length - 1);
    drawStrip(entries);
    drawRows(entries[category], moved);
    drawOptions();
    const progress = typeof model.progress === 'number' ? Math.round(model.progress * 100) + '%' : '';
    document.getElementById('status').textContent = [model.menu ? model.title : '', model.message, progress].filter(Boolean).join(' · ');
}
function selectCategory(i) {
    const next = Math.min(shownCategories().length - 1, Math.max(0, i));
    closeOptions();
    if (next === category) { draw(0); return; }
    const way = next > category ? 1 : -1;
    category = next;
    index = places[shownCategories()[category][0]] || 0;
    tick();
    draw(way);
}
function tick() { post({ tick: true }); }

/* ---- the side panel: a setting's choices, or the games to manage ---- */

function openOptions(item) {
    options = { id: item.id, index: Math.max(0, item.open ? 0 : item.value) };
    drawOptions(true);
}
function closeOptions() {
    if (!options) return;
    options = null;
    panel.classList.remove('open');
    panel.setAttribute('aria-hidden', 'true');
}
function drawOptions(opened) {
    if (!options) return;
    const item = rows.find(r => r.id === options.id);
    if (!item || !(item.open || item.values)) { closeOptions(); return; }
    options.rows = item.open
        ? item.open.map(s => ({ title: s.title, detail: s.detail, run: s.enabled ? () => post(s.id) : null }))
        : item.values.map((title, i) => ({ title, chosen: i === item.value, run: () => { post({ id: item.id, choose: i }); closeOptions(); } }));
    options.index = Math.min(options.index, options.rows.length - 1);
    const heading = label('h2', item.title);
    const box = document.createElement('div');
    box.className = 'choices';
    options.rows.forEach((row, i) => {
        const button = document.createElement('button');
        button.className = 'choice' + (i === options.index ? ' selected' : '') + (row.chosen ? ' chosen' : '');
        button.setAttribute('aria-disabled', String(!row.run));
        button.append(label('p', row.title));
        if (row.detail) button.append(label('small', row.detail));
        button.onclick = () => { options.index = i; if (row.run) row.run(); drawOptions(); };
        box.append(button);
    });
    const kept = panel.querySelector('.choices');
    const top = kept && !opened ? kept.scrollTop : 0;
    panel.replaceChildren(heading, box);
    box.scrollTop = top;
    panel.setAttribute('aria-label', item.title);
    panel.setAttribute('aria-hidden', 'false');
    panel.classList.add('open');
    if (opened === undefined) return;
    const at = box.children[options.index], over = at.offsetTop - box.offsetTop;
    if (over < box.scrollTop) box.scrollTop = over;
    else if (over + at.offsetHeight > box.scrollTop + box.clientHeight) box.scrollTop = over + at.offsetHeight - box.clientHeight;
}

/* ---- opening things ---- */

function activate(item) {
    if (!item || !item.enabled || model.busy || opening) return;
    if (item.open || (item.choosable && item.values && item.values.length > 1)) { openOptions(item); return; }
    if (!item.id) return;
    if (item.playable && !model.reduced) {
        opening = true; launch.textContent = nameOf(item); launch.hidden = false;
        setTimeout(() => { post(item.id); launch.hidden = true; opening = false; }, 450);
    } else post(item.id);
}
function back() {
    if (options) closeOptions();
    else if (model.menu) activate(model.items.find(s => s.id === 'resume') || model.items.find(s => groupOf(s) === 'Game'));
}
function move(key) {
    if (!model || model.busy || opening) return;
    const step = key === 'ArrowDown' ? 1 : key === 'ArrowUp' ? -1 : 0;
    if (options) {
        if (step) {
            options.index = Math.min(options.rows.length - 1, Math.max(0, options.index + step));
            tick(); drawOptions(false);
        } else if (key === 'Enter') { const row = options.rows[options.index]; if (row.run) row.run(); }
        else if (key === 'Escape' || key === 'ArrowLeft') closeOptions();
        return;
    }
    if (key === 'ArrowRight') selectCategory(category + 1);
    else if (key === 'ArrowLeft') selectCategory(category - 1);
    else if (step) { const was = index; select(index + step, true); if (index !== was) tick(); }
    else if (key === 'Enter') activate(rows[index]);
    else if (key === 'Escape') back();
}
window.addEventListener('keydown', e => {
    if (['ArrowRight', 'ArrowLeft', 'ArrowDown', 'ArrowUp', 'Enter', 'Escape'].includes(e.key)) { e.preventDefault(); move(e.key); }
});

/* ---- touch: the list scrolls by itself (momentum, bounce, snap); sideways swipes move the strip ---- */

list.addEventListener('scroll', () => {
    if (steering || !list.children.length) return;
    let near = 0;
    [...list.children].forEach((row, i) => {
        if (Math.abs(offsetOf(row) - list.scrollTop) < Math.abs(offsetOf(list.children[near]) - list.scrollTop)) near = i;
    });
    if (near !== index) { index = near; mark(); tick(); }
}, { passive: true });
list.addEventListener('pointerdown', () => { clearTimeout(steering); steering = 0; });

let drag = null, swallow = false;
const stepWidth = () => strip.firstElementChild ? strip.firstElementChild.offsetWidth : 80;
document.addEventListener('pointerdown', e => {
    swallow = false;
    if (!e.isPrimary || !model || model.busy || opening) return;
    drag = { x: e.clientX, y: e.clientY, last: e.clientX, time: e.timeStamp, speed: 0, on: false, edge: e.clientX < 28 };
});
document.addEventListener('pointermove', e => {
    if (!drag || !e.isPrimary) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.on) {
        if (Math.abs(dy) > 10 && Math.abs(dy) > Math.abs(dx)) { drag = null; return; }
        if (Math.abs(dx) < 8 || Math.abs(dx) < Math.abs(dy)) return;
        drag.on = true; swallow = true;
        if (!options) strip.classList.add('dragging');
    }
    const time = Math.max(1, e.timeStamp - drag.time);
    drag.speed = .6 * (e.clientX - drag.last) / time + .4 * drag.speed;
    drag.last = e.clientX; drag.time = e.timeStamp;
    if (options) { panel.style.transform = 'translateX(' + Math.max(0, dx) + 'px)'; return; }
    const end = (dx > 0 && category === 0) || (dx < 0 && category === shownCategories().length - 1);
    strip.style.setProperty('--drag', dx * (end ? .3 : 1) + 'px');
});
function release(e, cancelled) {
    if (!drag) return;
    const was = drag, dx = e.clientX - drag.x;
    drag = null;
    if (!was.on) return;
    strip.classList.remove('dragging'); strip.style.removeProperty('--drag'); panel.style.transform = '';
    if (cancelled) return;
    const flick = Math.abs(was.speed) > .3 && was.speed * dx > 0;
    if (options) { if (dx > 60 || (dx > 0 && flick)) closeOptions(); return; }
    if (model.menu && was.edge && dx > 60) { back(); return; }
    let steps = Math.round((dx + was.speed * 110) / stepWidth());
    if (!steps && (Math.abs(dx) > 36 || flick)) steps = Math.sign(dx);
    if (steps) selectCategory(category - steps);
}
document.addEventListener('pointerup', e => release(e, false));
document.addEventListener('pointercancel', e => release(e, true));
// A swipe is not a tap. A tap outside the open panel closes it. The list covers the whole
// screen so that it scrolls from anywhere, so a tap on the strip arrives here first.
document.addEventListener('click', e => {
    if (swallow) { swallow = false; e.preventDefault(); e.stopPropagation(); return; }
    if (options && !panel.contains(e.target)) { e.preventDefault(); e.stopPropagation(); closeOptions(); return; }
    if (e.target !== list || !model || model.busy) return;
    const button = [...strip.children].find(b => {
        const r = b.getBoundingClientRect();
        return e.clientX >= r.left && e.clientX < r.right && e.clientY >= r.top - 8 && e.clientY < r.bottom;
    });
    if (button) button.click();
}, true);
// A trackpad's sideways swipe on the Mac.
let wheel = 0, wheelTime = 0;
document.addEventListener('wheel', e => {
    if (!model || model.busy || options || Math.abs(e.deltaX) <= Math.abs(e.deltaY)) return;
    if (e.timeStamp - wheelTime > 200) wheel = 0;
    wheelTime = e.timeStamp; wheel += e.deltaX;
    if (Math.abs(wheel) > 90) { selectCategory(category + Math.sign(wheel)); wheel = 0; }
}, { passive: true });
document.addEventListener('touchstart', () => {}, { passive: true });   // lets :active show while a finger is down
new ResizeObserver(() => { if (model) { fit(); select(index, false); } }).observe(list);

/* ---- the host ---- */

window.launcherPad = move;
window.launcherUpdate = next => {
    model = next;
    if (model.reduced || model.busy) video.pause(); else video.play().catch(() => {});
    draw(0);
    if (!booted && model.boot && !model.menu) {
        launch.textContent = 'PlayStation 3'; launch.hidden = false;
        setTimeout(() => launch.hidden = true, 900);
    }
    booted = true;
};
function clock() {
    const date = new Date();
    document.getElementById('date').textContent = date.toLocaleDateString(undefined, { day: 'numeric', month: 'numeric' }) + '   ' + date.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
}
clock(); setInterval(clock, 1000);
post({ ready: true });
