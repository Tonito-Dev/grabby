import React from "react";
import { HistoryItem } from "../types/download";

interface HistoryListProps {
  history: HistoryItem[];
  onOpenFile: (filename: string) => void;
  onOpenFolder: () => void;
  onRemove: (id: string) => void;
  onRedownload: (url: string) => void;
}

function formatBytes(bytes: number): string {
  if (bytes <= 0) return "?";
  const units = ["B", "KB", "MB", "GB", "TB"];
  let unitIndex = 0;
  let size = bytes;
  while (size >= 1024 && unitIndex < units.length - 1) {
    size /= 1024;
    unitIndex++;
  }
  return `${size.toFixed(1)} ${units[unitIndex]}`;
}

function formatTime(ms: number): string {
  const date = new Date(ms);
  return date.toLocaleDateString(undefined, {
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function getStatusColor(status: string): string {
  switch (status.toLowerCase()) {
    case "complete":
      return "status-complete";
    case "failed":
      return "status-failed";
    default:
      return "status-pending";
  }
}

function getStatusIcon(status: string): string {
  switch (status.toLowerCase()) {
    case "complete":
      return "\u2713";
    case "failed":
      return "\u2717";
    default:
      return "\u00B7";
  }
}

function HistoryList({
  history,
  onOpenFile,
  onOpenFolder,
  onRemove,
  onRedownload,
}: HistoryListProps) {
  const sorted = [...history].sort((a, b) => b.completedAt - a.completedAt);

  return (
    <div className="download-list">
      {sorted.map((item) => {
        const isComplete = item.status.toLowerCase() === "complete";
        const isFailed = item.status.toLowerCase() === "failed";

        return (
          <div
            key={item.id}
            className={`download-card history-card ${isComplete ? "download-complete" : ""}`}
          >
            <div className="download-header">
              <span className="download-filename">{item.filename}</span>
              <span
                className={`download-status ${getStatusColor(item.status)}`}
              >
                {getStatusIcon(item.status)} {item.status}
              </span>
            </div>

            <div className="history-meta">
              <span className="history-size">{formatBytes(item.totalBytes)}</span>
              <span className="history-date">{formatTime(item.completedAt)}</span>
            </div>

            {item.error && <div className="download-error">{item.error}</div>}

            <div className="download-actions">
              {isComplete && (
                <>
                  <button
                    className="btn btn-small btn-primary"
                    onClick={() => onOpenFile(item.filename)}
                  >
                    Open
                  </button>
                  <button
                    className="btn btn-small btn-secondary"
                    onClick={onOpenFolder}
                  >
                    Folder
                  </button>
                </>
              )}
              <button
                className="btn btn-small btn-success"
                onClick={() => onRedownload(item.url)}
              >
                Re-download
              </button>
              <button
                className="btn btn-small btn-danger"
                onClick={() => onRemove(item.id)}
              >
                Remove
              </button>
            </div>
          </div>
        );
      })}
    </div>
  );
}

export default HistoryList;
