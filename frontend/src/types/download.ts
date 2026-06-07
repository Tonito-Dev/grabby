export interface DownloadInfo {
  id: string;
  filename: string;
  url: string;
  received: number;
  total: number;
  speed: number;
  status: string;
  addedAt: number;
  error?: string;
}

export type ViewState = "list" | "addURL" | "settings";
