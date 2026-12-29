// Run after the bridge build. The two JVMs intentionally share only the checkpoint.
import {spawnSync} from 'node:child_process';
import {mkdtempSync, rmSync, existsSync} from 'node:fs';
import {delimiter, join} from 'node:path';
import {fileURLToPath} from 'node:url';
const cwd = fileURLToPath(new URL('../', import.meta.url));
const opts = {cwd, windowsHide: true, encoding: 'utf8'};
const info = spawnSync('java', ['-XshowSettings:properties', '-version'], opts);
const home = info.stderr?.match(/^\s*java.home = (.+)$/m)?.[1].trim();
if (!home) throw new Error('Cannot locate JDK');
const dir = mkdtempSync(join(cwd, 'target', 'save-disk-'));
const file = join(dir, 'checkpoint.json');
try {
  for (const step of ['save', 'restore']) {
    console.log('Save Disk check - ' + step);
    const result = spawnSync(join(home, 'bin', process.platform === 'win32' ? 'java.exe' : 'java'),
      ['-Xmx3g', '-cp', ['target/test-classes', 'target/classes', 'target/lib/*'].join(delimiter),
        'forgeui.bridge.SaveDiskCheck', file, step], {...opts, stdio: 'inherit', timeout: 120000});
    if (result.error) throw result.error;
    if (result.status !== 0 || !existsSync(file)) throw new Error(step + ' failed');
  }
} finally {
  rmSync(dir, {recursive: true, force: true});
}
