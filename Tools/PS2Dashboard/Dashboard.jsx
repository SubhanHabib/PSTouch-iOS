import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { BootScreen } from 'upstream/components/BootScreen';
import { MainMenu } from 'upstream/blocks/MainMenu';
import { VersionInformation } from 'upstream/blocks/VersionInformation';
import { Screen } from 'upstream/components/Screen';
import { HintBar } from 'upstream/components/HintBar';
import { Clock } from 'upstream/components/Clock';
import { Rods } from 'upstream/components/Rods';
import { Disc } from 'upstream/components/Disc';
import { Cube } from 'upstream/components/Cube';
import { IconTile } from 'upstream/components/IconTile';
import { osdKey } from 'upstream/system/keys';
import 'upstream/tokens/variables.css';
import './host.css';

const post = message => window.webkit.messageHandlers.launcher.postMessage(message);
const tick = () => post({ tick: true });
const clamp = (i, count) => Math.min(Math.max(i, 0), Math.max(count - 1, 0));
const nameOf = item => item.playable ? item.title.replace(/^Play /, '') : item.title;
const valueOf = item => item.values?.[item.value] ?? item.detail;
const mouse = window.matchMedia('(hover: hover)').matches;   // on a touch screen a hover handler eats the first tap

/* ---- what goes where ---- */

const isStorage = item => item.group === 'Storage';
const isSync = item => item.id === 'sync-saves';
// The settings pages, in order; a page without rows is left out.
function pagesOf(items) {
    const rest = items.filter(item => item.group !== 'Game');
    const saves = [...rest.filter(isSync), ...rest.filter(isStorage)];
    const controls = rest.filter(item => item.group === 'Controls');
    const graphics = rest.filter(item => !saves.includes(item) && !controls.includes(item));
    return [['Graphics', graphics, 200], ['Controls', controls, 180], ['Saves', saves, 245]]
        .filter(([, rows]) => rows.length).map(([name, rows, hue]) => ({ name, rows, hue }));
}

/* ---- touch: lists scroll by themselves (momentum, bounce); sideways swipes come here ---- */

let onSwipe = null, drag = null, swallow = false;
document.addEventListener('pointerdown', e => {
    swallow = false;
    drag = e.isPrimary ? { x: e.clientX, y: e.clientY, last: e.clientX, time: e.timeStamp, speed: 0, axis: '', edge: e.clientX < 28 } : null;
});
document.addEventListener('pointermove', e => {
    if (!drag || !e.isPrimary || !(e.buttons & 1)) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.axis) {
        if (Math.max(Math.abs(dx), Math.abs(dy)) < 9) return;
        drag.axis = Math.abs(dx) > Math.abs(dy) ? 'x' : 'y';
        swallow = true;
    }
    const time = Math.max(1, e.timeStamp - drag.time);
    drag.speed = .6 * (e.clientX - drag.last) / time + .4 * drag.speed;
    drag.last = e.clientX; drag.time = e.timeStamp;
    if (drag.axis === 'x') document.documentElement.style.setProperty('--drag', dx * .35 + 'px');
});
function release(e, cancelled) {
    if (!drag) return;
    const { x, y, axis, speed, edge } = drag, dx = e.clientX - x, dy = e.clientY - y;
    drag = null;
    document.documentElement.style.removeProperty('--drag');
    if (cancelled || !axis || !onSwipe) return;
    if (axis === 'x' && (Math.abs(dx) > 48 || (Math.abs(speed) > .3 && speed * dx > 0))) onSwipe(dx > 0 ? 'right' : 'left', edge);
    if (axis === 'y' && Math.abs(dy) > 24) onSwipe(dy > 0 ? 'down' : 'up', edge);
}
document.addEventListener('pointerup', e => release(e, false));
document.addEventListener('pointercancel', e => release(e, true));
document.addEventListener('click', e => {   // a swipe is not a tap
    if (swallow) { swallow = false; e.preventDefault(); e.stopPropagation(); }
}, true);
document.addEventListener('touchstart', () => {}, { passive: true });   // lets :active show while a finger is down

function press(key) {
    document.querySelector('.ps2-screen')?.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }));
}
// Brings the chosen row or tile into its list, clear of the faded edges.
function reveal(list, node) {
    if (!list || !node) return;
    const pad = 28, a = list.getBoundingClientRect(), b = node.getBoundingClientRect();
    if (b.top < a.top + pad) list.scrollTop += b.top - a.top - pad;
    else if (b.bottom > a.bottom - pad) list.scrollTop += b.bottom - a.bottom + pad;
}

/* ---- Browser and game menu: discs and cubes ---- */

function Tiles({ className, ground, title, tiles, index, setIndex, onBack, info, model }) {
    const grid = useRef(null);
    const at = clamp(index, tiles.length);
    useLayoutEffect(() => reveal(grid.current, grid.current?.children[at]), [at]);
    const pick = i => { if (i !== at) { setIndex(i); tick(); } };
    return <Screen className={'recomp-page ' + className} ground={ground} label={title} autoFocus focusable
        onKeyDown={e => {
            const key = osdKey(e);
            if (!key || model.busy) return;
            e.preventDefault();
            if (key === 'back') return onBack();
            if (key === 'confirm') return tiles[at]?.open();
            const nodes = [...grid.current.children];
            const columns = nodes.filter(n => n.offsetTop === nodes[0].offsetTop).length;
            const step = { left: -1, right: 1, up: -columns, down: columns }[key];
            if (!step) return;
            const next = at + step;
            // Down from the last full row reaches a shorter row's last tile.
            if (next >= tiles.length && key === 'down' && Math.floor(at / columns) < Math.floor((tiles.length - 1) / columns)) pick(tiles.length - 1);
            else if (next >= 0 && next < tiles.length) pick(next);
        }}>
        <div className="recomp-heading">{title}</div>
        <div className="recomp-grid recomp-slide" ref={grid}>
            {tiles.map((tile, i) => <IconTile key={tile.id} label={tile.label} selected={at === i} showLabel
                icon={tile.disc ? <Disc size="var(--disc)" spin={at === i} /> : <Cube size="var(--cube)" tint={tile.tint} />}
                onHover={mouse ? () => setIndex(i) : undefined}
                onSelect={() => { pick(i); tile.open(); }} />)}
        </div>
        <div className="recomp-info" role="status">
            <span>{info(tiles[at])}</span>
            {typeof model.progress === 'number' && <progress max="1" value={model.progress} />}
        </div>
        <HintBar placement="screen" hints={[{ glyph: 'cross', label: 'Enter', action: 'confirm', onPress: () => tiles[at]?.open() },
            { glyph: 'circle', label: 'Back', action: 'back', onPress: onBack }]} />
    </Screen>;
}

/* ---- System Configuration: every setting on one page, with the crystal wheel beside it ---- */

const CUBES = [[12, 18, .15, 34], [74, 8, .11, 38], [2, 74, .13, 31], [82, 72, .17, 40], [50, 46, .1, 36]];

function Configuration({ model, pages, page, setPage, onExit, activate }) {
    const list = useRef(null);
    const [index, setIndex] = useState(0);         // -1: the page names have the cursor
    const [choosing, setChoosing] = useState(null);  // the value under the cursor while a setting's list is open
    const now = clamp(pages.findIndex(p => p.name === page), pages.length);
    const { name, rows, hue } = pages[now] ?? { name: '', rows: [], hue: 200 };
    const at = index < 0 ? -1 : clamp(index, rows.length), item = rows[at];
    const open = choosing != null && item?.values;
    const listed = r => r.choosable && r.values?.length > 1;
    const turn = to => {
        if (to < 0 || to >= pages.length || to === now) return;
        setPage(pages[to].name); setIndex(index < 0 ? -1 : 0); setChoosing(null); tick();
        if (list.current) list.current.scrollTop = 0;
    };
    const enter = r => {
        if (!r?.enabled || model.busy) return;
        if (listed(r)) setChoosing(Math.max(0, r.value)); else activate(r);
    };
    const keep = i => { if (i !== item.value) post({ id: item.id, choose: i }); setChoosing(null); };
    const shift = (r, by) => {
        if (!listed(r) || model.busy) return;
        post({ id: r.id, choose: (Math.max(0, r.value) + by + r.values.length) % r.values.length });
    };
    const leave = () => open ? setChoosing(null) : onExit();
    useLayoutEffect(() => reveal(list.current, list.current?.querySelector('[data-cursor]')), [at, choosing, now]);
    useEffect(() => {
        onSwipe = (way, edge) => {
            if (way === 'right') { if (edge || open || now === 0) leave(); else turn(now - 1); }
            else if (way === 'left' && !open) turn(now + 1);
        };
        return () => { onSwipe = null; };
    });
    return <Screen className="recomp-page recomp-config" ground="nebula" label="System Configuration" autoFocus focusable
        onKeyDown={e => {
            const key = osdKey(e);
            if (!key || model.busy) return;
            e.preventDefault();
            const step = { up: -1, down: 1 }[key], side = { left: -1, right: 1 }[key];
            if (key === 'back') leave();
            else if (open) {
                if (step || side) { setChoosing(clamp(choosing + (step || side), item.values.length)); tick(); }
                else if (key === 'confirm') keep(choosing);
            } else if (key === 'triangle') turn((now + 1) % pages.length);
            else if (step) { const to = Math.min(at + step, rows.length - 1); if (to >= -1 && to !== at) { setIndex(to); tick(); } }
            else if (side) { if (at < 0) turn(now + side); else shift(item, side); }
            else if (key === 'confirm') { if (at < 0) setIndex(0); else enter(item); }
        }}>
        <div className="recomp-wheel" aria-hidden="true">
            <Rods size="var(--wheel)" hue={hue} enter />
            {CUBES.map(([x, y, size, speed], i) => <Cube key={i} size={`calc(var(--wheel) * ${size})`} speed={speed} spin="tumble"
                tint={at >= 0 && i === at % CUBES.length ? 'rgba(90, 170, 255, 0.4)' : undefined}
                style={{ position: 'absolute', left: x + '%', top: y + '%', '--cube-phase': i * 7 }} />)}
        </div>
        <Clock split className="recomp-clock" />
        <div className="recomp-panel">
            <div className="recomp-heading">System Configuration</div>
            <div className="recomp-tabs" role="tablist">
                {pages.map((p, i) => <button key={p.name} type="button" role="tab" tabIndex={-1} aria-selected={i === now}
                    className={(i === now ? 'on ' : '') + (at < 0 && i === now ? 'cursor' : '')} onClick={() => turn(i)}>{p.name}</button>)}
            </div>
            <div className="recomp-rows recomp-slide" ref={list} key={name}>
                {rows.map((r, i) => {
                    const chosen = i === at, listing = chosen && open;
                    return <div key={r.id} className={'recomp-row' + (chosen ? ' on' : '')} data-cursor={chosen && !listing ? '' : undefined}>
                        <button type="button" tabIndex={-1} className="recomp-line" aria-expanded={listed(r) ? !!listing : undefined}
                            disabled={!r.enabled} onClick={() => { setIndex(i); if (listing) setChoosing(null); else enter(r); }}>
                            <span>{r.title}</span>
                            {!listing && <b>{valueOf(r)}</b>}
                        </button>
                        {chosen && !listing && listed(r) && <>
                            <button type="button" tabIndex={-1} className="recomp-step back" aria-label="Previous value" onClick={() => shift(r, -1)} />
                            <button type="button" tabIndex={-1} className="recomp-step" aria-label="Next value" onClick={() => shift(r, 1)} />
                        </>}
                        {listing && <div className="recomp-choices" role="radiogroup" aria-label={r.title}>
                            {r.values.map((value, v) => <button key={value} type="button" role="radio" tabIndex={-1} aria-checked={v === r.value}
                                data-cursor={v === choosing ? '' : undefined} className={v === choosing ? 'on' : ''} onClick={() => keep(v)}>{value}</button>)}
                        </div>}
                    </div>;
                })}
                {!rows.length && <Clock className="recomp-line" />}
            </div>
            {model.message && <div className="recomp-info" role="status">{model.message}</div>}
        </div>
        <HintBar placement="screen" hints={[{ glyph: 'cross', label: 'Enter', action: 'confirm', onPress: () => press('Enter') },
            { glyph: 'circle', label: 'Back', action: 'back', onPress: leave },
            ...(pages.length > 1 && !open ? [{ glyph: 'triangle', label: pages[(now + 1) % pages.length].name, end: true, action: 'triangle', onPress: () => turn((now + 1) % pages.length) }] : [])]} />
    </Screen>;
}

/* ---- the whole launcher ---- */

function Dashboard({ model }) {
    const [page, setPage] = useState(model.menu ? 'overlay' : model.boot ? 'boot' : 'home');
    const [homeItem, setHomeItem] = useState('browser');
    const [index, setIndex] = useState(0);
    const [tab, setTab] = useState('');
    const [opening, setOpening] = useState(null);
    const pages = pagesOf(model.items);
    const games = model.items.filter(item => item.group === 'Game');
    function activate(item) {
        if (model.busy || opening || !item?.enabled) return;
        if (item.playable && !model.reduced) setOpening(item);
        else post(item.id);
    }
    const resume = games.find(item => item.id === 'resume') || games[0];
    const go = next => { setPage(next); if (next !== 'overlay') setIndex(0); };
    const home = () => go(model.menu ? 'overlay' : 'home');
    const back = () => page === 'overlay' ? activate(resume) : home();
    useEffect(() => {
        if (!opening) return;
        const timer = setTimeout(() => { post(opening.id); setOpening(null); }, 450);
        return () => clearTimeout(timer);
    }, [opening]);
    // Native gamepad events enter through the same keyboard path as the upstream OSD.
    window.launcherPad = key => { if (!model.busy && !opening) press(key); };
    useEffect(() => {
        if (page === 'config') return;   // System Configuration has its own: sideways turns its pages
        onSwipe = (way, edge) => {
            if (model.busy || opening) return;
            if (page === 'home') {
                if (way === 'up' || way === 'down') { press(way === 'up' ? 'ArrowDown' : 'ArrowUp'); tick(); }
            } else if (way === 'right' && page !== 'boot' && (page !== 'overlay' || edge)) back();
        };
        return () => { onSwipe = null; };
    });
    if (opening) return <Screen ground="void" label="Launching game"><div className="ps2-osd-message">{nameOf(opening)}</div></Screen>;
    if (page === 'boot') return <div onClick={home}><BootScreen onComplete={home} /></div>;
    if (page === 'home') return <MainMenu className="recomp-page recomp-home" autoFocus selectedId={homeItem} onCursor={setHomeItem}
        items={[{ id: 'browser', label: 'Browser', onSelect: () => go('browser') },
                { id: 'config', label: 'System Configuration', onSelect: () => go('config') }]}
        onVersion={() => go('version')} />;
    if (page === 'version') return <VersionInformation autoFocus onExit={home}
        rows={[{ label: 'Console', value: 'PlayStation 2' }, { label: 'Launcher', value: model.version }, { label: 'Build', value: model.build }]} />;
    if (page === 'config') return <Configuration model={model} pages={pages} page={tab} setPage={setTab} onExit={home} activate={activate} />;
    const tile = item => ({ id: item.id, label: nameOf(item).replace('Need for Speed', 'Need\u00a0for\u00a0Speed'), detail: item.detail, disc: item.playable, open: () => activate(item) });
    if (page === 'overlay') {
        // Return first, then one cube for each settings page, and quit last.
        const quit = games.filter(item => item !== resume);
        const tiles = [...(resume ? [{ ...tile(resume), tint: 'rgba(90, 170, 255, 0.4)' }] : []),
            ...pages.map(p => ({ id: 'page-' + p.name, label: p.name, detail: p.rows.map(r => r.title).slice(0, 3).join(', '),
                open: () => { setTab(p.name); setPage('config'); } })), ...quit.map(tile)];
        return <Tiles className="recomp-pause" ground="nebula" title={model.title} tiles={tiles} index={index} setIndex={setIndex}
            onBack={back} model={model} info={t => model.message || t?.detail} />;
    }
    return <Tiles className="recomp-browser" ground="fog" title="Browser" tiles={games.map(tile)} index={index} setIndex={setIndex}
        onBack={back} model={model} info={t => model.message || t?.detail} />;
}
const root = createRoot(document.getElementById('dashboard'));
window.launcherUpdate = model => root.render(<Dashboard model={model} />);
post({ ready: true });
