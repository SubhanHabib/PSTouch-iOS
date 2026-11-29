import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { build } from 'esbuild';

const revision = '5de03578b2d8c525c7598cc11e2fa1730589ccfa';
const temporary = mkdtempSync(join(tmpdir(), 'recomp-ps2ui-'));
try {
    const checkout = process.env.PS2UI_CHECKOUT || join(temporary, 'ps2ui');
    if (!process.env.PS2UI_CHECKOUT) {
        execFileSync('git', ['clone', '--quiet', 'https://github.com/t1mdurden/ps2ui', checkout]);
        execFileSync('git', ['-C', checkout, 'checkout', '--quiet', revision]);
    }
    if (execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim() !== revision)
        throw new Error('Unexpected ps2ui source revision');
    const output = resolve('../../Sources/RecompLauncherUI/Resources/PS2Dashboard');
    await build({
        entryPoints: ['Dashboard.jsx'], bundle: true, minify: true, target: 'safari16',
        define: { 'process.env.NODE_ENV': '"production"' }, outfile: join(output, 'dashboard.js'),
        alias: { upstream: join(checkout, 'src') }, nodePaths: [resolve('node_modules')],
        legalComments: 'none', logOverride: { 'ignored-bare-import': 'silent' },
    });
    const licenses = [join(checkout, 'LICENSE'), ...['react', 'react-dom', 'scheduler'].map(p => 'node_modules/' + p + '/LICENSE')];
    writeFileSync(join(output, 'LICENSES.txt'), licenses.map(p => readFileSync(p, 'utf8')).join('\n\n'));
} finally {
    rmSync(temporary, { recursive: true, force: true });
}
