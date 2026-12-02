import React, { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { BootScreen } from 'upstream/components/BootScreen';
import { MainMenu } from 'upstream/blocks/MainMenu';
import { SystemConfiguration } from 'upstream/blocks/SystemConfiguration';
import { VersionInformation } from 'upstream/blocks/VersionInformation';
import { Screen } from 'upstream/components/Screen';
import { HintBar } from 'upstream/components/HintBar';
import { Disc } from 'upstream/components/Disc';
import { Cube } from 'upstream/components/Cube';
import { IconTile } from 'upstream/components/IconTile';
import { osdKey } from 'upstream/system/keys';
import 'upstream/tokens/variables.css';
import './host.css';

function Dashboard({ model }) {
    const [page, setPage] = useState(model.menu ? 'overlay' : model.boot ? 'boot' : 'home');
    const [homeItem, setHomeItem] = useState('browser');
    const [index, setIndex] = useState(0);
    const [opening, setOpening] = useState(null);
    const settings = model.items.filter(item => item.group !== 'Game');
    // The game menu shows every row the host sends (return, settings, quit) in its order.
    const rows = model.menu ? model.items : model.items.filter(item => item.group === 'Game');
    const valueOf = item => item.values?.[item.value];
    const tileLabel = item => valueOf(item) ? item.title + ': ' + valueOf(item) : item.title;
    const selected = Math.min(index, Math.max(0, rows.length - 1));
    function go(next) { setPage(next); setIndex(0); }
    function send(id) { window.webkit.messageHandlers.launcher.postMessage(id); }
    function activate(item) {
        if (model.busy || opening || !item?.enabled) return;
        if (item.playable && !model.reduced) setOpening(item);
        else send(item.id);
    }
    useEffect(() => {
        if (!opening) return;
        const timer = setTimeout(() => { send(opening.id); setOpening(null); }, 450);
        return () => clearTimeout(timer);
    }, [opening]);
    useEffect(() => {
        document.querySelector('[aria-current="true"].ps2-tile')?.scrollIntoView({ block: 'nearest' });
    }, [page, selected]);
    // Native gamepad events enter through the same keyboard path as the upstream OSD.
    window.launcherPad = key => {
        if (!model.busy && !opening)
            document.querySelector('.ps2-screen')?.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }));
    };
    const home = () => go('home');
    const back = () => page === 'overlay' ? activate(rows.find(item => item.id === 'resume') || rows[0]) : home();
    if (opening) return <Screen ground="void" label="Launching game"><div className="ps2-osd-message">{opening.title}</div></Screen>;
    if (page === 'boot') return <div onClick={home}><BootScreen onComplete={home} /></div>;
    if (page === 'home') return <MainMenu autoFocus selectedId={homeItem} onCursor={setHomeItem}
        items={[{id:'browser', label:'Browser', onSelect:() => go('browser')},
                {id:'config', label:'System Configuration', onSelect:() => go('config')}]}
        onVersion={() => go('version')} />;
    if (page === 'version') return <VersionInformation autoFocus onExit={home}
        rows={[{ label:'Console', value:'PlayStation 2' }, { label:'Launcher', value:model.version }, { label:'Build', value:model.build }]} />;
    if (page === 'config') {
        // Settings rows with a list (GameSettings) offer their real values; others cycle.
        const options = settings.length ? settings.map(item => item.values?.length ? ({
            id:item.id, label:item.title, value:valueOf(item) ?? item.detail, values:item.values
        }) : ({
            id:item.id, label:item.title, value:item.detail, values:['On','Off']
        })) : [{id:'clock', label:'Clock Adjustment'}];
        return <SystemConfiguration key={settings.map(item => item.id).join()} autoFocus options={options} onExit={home}
            onChange={(id,value) => {
                const item = settings.find(s => s.id === id);
                if (!item?.enabled) return;
                if (item.values?.length && item.choosable) {
                    const index = item.values.indexOf(value);
                    if (index >= 0 && index !== item.value) window.webkit.messageHandlers.launcher.postMessage({id, choose:index});
                } else if (item.detail !== value) send(id);
            }} />;
    }
    const overlay = page === 'overlay';
    return <Screen className="recomp-browser" ground={overlay ? 'nebula' : 'fog'} label={overlay ? model.title : 'Browser'} autoFocus focusable
        onKeyDown={e => {
            const key = osdKey(e);
            if (!key || model.busy) return;
            e.preventDefault();
            if (key === 'back') return back();
            if (key === 'confirm') return activate(rows[selected]);
            const columns = Number(getComputedStyle(document.documentElement).getPropertyValue('--columns'));
            const step = {left:-1, right:1, up:-columns, down:columns}[key];
            if (step) setIndex(Math.min(rows.length - 1, Math.max(0, selected + step)));
        }}>
        <div className="recomp-heading">{overlay ? model.title : 'Browser'}</div>
        <div className="recomp-grid">
            {rows.map((item,i) => <IconTile key={item.id} label={tileLabel(item)} selected={selected === i}
                showLabel icon={item.playable || item.id === 'image' ? <Disc size="calc(var(--u) * 72)" spin={selected === i} /> : <Cube size="calc(var(--u) * 40)" />}
                onHover={() => setIndex(i)} onSelect={() => { setIndex(i); activate(item); }} />)}
        </div>
        <div className="recomp-info" role="status">{rows[selected]?.detail}
            {model.message && <div>{model.message}</div>}
            {typeof model.progress === 'number' && <progress max="1" value={model.progress}/>}
        </div>
        <HintBar placement="screen" hints={[{glyph:'cross', label:'Enter', onPress:() => activate(rows[selected])},
            {glyph:'circle', label:'Back', onPress:back}]} />
    </Screen>;
}
const root = createRoot(document.getElementById('dashboard'));
window.launcherUpdate = model => root.render(<Dashboard model={model}/>);
window.webkit.messageHandlers.launcher.postMessage({ready:true});
