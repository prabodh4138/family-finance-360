export const CURRENT_LIVE_BUILD_ID: string =
  typeof __LIVE_BUILD_ID__ !== 'undefined' ? __LIVE_BUILD_ID__ : 'dev';

export const CURRENT_LIVE_BUILT_AT: string =
  typeof __LIVE_BUILT_AT__ !== 'undefined' ? __LIVE_BUILT_AT__ : '';

export function isAndroidShell(): boolean {
  return typeof window !== 'undefined' && Boolean(window.AndroidApp);
}

export async function checkRemoteLiveBuild(): Promise<{ updateAvailable: boolean; remoteBuildId?: string }> {
  if (!import.meta.env.PROD || typeof window === 'undefined') {
    return { updateAvailable: false };
  }
  try {
    const resp = await fetch(`/live-version.json?t=${Date.now()}`, {
      cache: 'no-store',
      headers: { 'Cache-Control': 'no-cache' },
    });
    if (!resp.ok) return { updateAvailable: false };
    const data = (await resp.json()) as { buildId?: string };
    if (data.buildId && data.buildId !== CURRENT_LIVE_BUILD_ID) {
      return { updateAvailable: true, remoteBuildId: data.buildId };
    }
  } catch {
    // Offline or Render waking up; ignore silently
  }
  return { updateAvailable: false };
}

export async function applyLiveUpdateNow(remoteBuildId: string): Promise<void> {
  try {
    if ('caches' in window) {
      const keys = await caches.keys();
      await Promise.all(keys.map((k) => caches.delete(k)));
    }
  } catch {
    // Ignore cache API issues
  }
  if (window.AndroidApp?.forceLiveRefresh) {
    window.AndroidApp.forceLiveRefresh(remoteBuildId);
    return;
  }
  const url = new URL(window.location.href);
  url.searchParams.set('v', remoteBuildId);
  window.location.replace(url.toString());
}

export function shareOrDownloadText(filename: string, content: string, mimeType: string) {
  if (window.AndroidApp?.shareTextFile) {
    window.AndroidApp.shareTextFile(filename, content, mimeType);
    return;
  }
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}
