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

export interface HistoryItem {
  id: string;
  url: string;
  filename: string;
  status: string;
  totalBytes: number;
  error?: string;
  addedAt: number;
  completedAt: number;
}

export type ViewFilter = "active" | "history";
