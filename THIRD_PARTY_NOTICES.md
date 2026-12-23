# Third-party notices

Everything in this repository is under the MIT license in `LICENSE`, except the files listed below.

## PS2 dashboard

`Sources/PSTouchLauncher/Resources/PS2Dashboard/` is built by `Tools/PS2Dashboard` from [ps2ui](https://github.com/t1mdurden/ps2ui/tree/5de03578b2d8c525c7598cc11e2fa1730589ccfa), React, React DOM and Scheduler. All of them are MIT licensed. Their notices ship next to the build in `LICENSES.txt`.

`PS2Menu.swift` and `PS2Objects.swift` are a native rewrite that follows ps2ui's layout, colours and motion, so its notice covers them too. An app that uses them must include this text:

> MIT License. Copyright (c) 2026 PS2UI contributors
>
> Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## PS3 dashboard (placeholder, not MIT)

`Sources/PSTouchLauncher/Resources/PS3Dashboard/xmb.css` and everything in `Sources/PSTouchLauncher/Resources/PS3Dashboard/images/` (the category icons and `vid.mp4`, the wave video) come from [xmb-on-web](https://github.com/menonparik/xmb-on-web/tree/c0f45bd8b78b097e068b9d928e42d3e4201695a3). That project has no license file, so these files are **not** covered by this repository's MIT license. They are placeholders. Replace them with original work before the repository is made public (see `ROADMAP.md`).

`host.css`, `host.js` and `index.html` in the same folder are original to this repository and are MIT licensed.

## Touch controller

`Sources/PSTouchCore/ControllerView.m` began as the iOS pad from the author's own inFAMOUSreborn project (commit `7da6c1e`). It has the same author and is MIT licensed here.

## Trademarks

PlayStation, PS1, PS2, PS3 and XMB are trademarks of Sony Interactive Entertainment. This project is independent and is not affiliated with or endorsed by Sony. It ships no Sony system software or assets.
