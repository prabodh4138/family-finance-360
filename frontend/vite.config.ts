import { execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { defineConfig, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';

function resolveLiveBuildId(): string {
  const renderSha = process.env.RENDER_GIT_COMMIT?.trim();
  if (renderSha) {
    return `${renderSha.slice(0, 7)}-${Date.now().toString(36)}`;
  }
  try {
    const gitSha = execSync('git rev-parse --short HEAD', { stdio: ['ignore', 'pipe', 'ignore'] })
      .toString()
      .trim();
    if (gitSha) {
      return `${gitSha}-${Date.now().toString(36)}`;
    }
  } catch {
    // Fallback when .git is absent during static image builds
  }
  return `build-${Date.now().toString(36)}`;
}

const LIVE_BUILD_ID = resolveLiveBuildId();
const LIVE_BUILT_AT = new Date().toISOString();

function liveVersionManifestPlugin(): Plugin {
  return {
    name: 'live-version-manifest',
    writeBundle(options) {
      const outDir = options.dir || path.resolve('dist');
      fs.mkdirSync(outDir, { recursive: true });
      fs.writeFileSync(
        path.join(outDir, 'live-version.json'),
        JSON.stringify({ buildId: LIVE_BUILD_ID, builtAt: LIVE_BUILT_AT }, null, 2),
      );
    },
  };
}

export default defineConfig({
  plugins: [react(), liveVersionManifestPlugin()],
  define: {
    __LIVE_BUILD_ID__: JSON.stringify(LIVE_BUILD_ID),
    __LIVE_BUILT_AT__: JSON.stringify(LIVE_BUILT_AT),
  },
});
