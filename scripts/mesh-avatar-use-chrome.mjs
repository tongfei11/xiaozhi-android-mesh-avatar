// Process-local adapter for Studio CLI tools. Reuse the installed Chrome; no browser download.
import { createRequire } from 'node:module';
import { existsSync } from 'node:fs';
const chromePath = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
if (!existsSync(chromePath)) throw new Error('Chrome was not found. Set CHROME_PATH to the installed browser executable.');
const studioRequire = createRequire(new URL('../.local/mesh-avatar-studio/package.json', import.meta.url));
const { chromium } = studioRequire('playwright');
const launch = chromium.launch.bind(chromium);
chromium.executablePath = () => chromePath;
chromium.launch = (options = {}) => launch({ ...options, executablePath: chromePath });
