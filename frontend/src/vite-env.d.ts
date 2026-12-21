/// <reference types="vite/client" />

export interface AndroidOcrLine {
  text: string;
  left: number;
  top: number;
  right: number;
  bottom: number;
}

export interface AndroidOcrScanResult {
  canceled?: boolean;
  error?: string;
  imageWidth?: number;
  imageHeight?: number;
  fullText?: string;
  lines?: AndroidOcrLine[];
}

export interface AndroidAppBridge {
  pickAndScanScreenshot?: () => void;
  shareTextFile?: (filename: string, content: string, mimeType: string) => void;
  forceLiveRefresh?: (newBuildId: string) => void;
  getBuildInfo?: () => string;
}

declare global {
  const __LIVE_BUILD_ID__: string;
  const __LIVE_BUILT_AT__: string;

  interface Window {
    AndroidApp?: AndroidAppBridge;
    __onAndroidOcrResult?: (payload: AndroidOcrScanResult) => void;
  }
}
