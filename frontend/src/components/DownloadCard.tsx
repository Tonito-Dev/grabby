import React from "react";
import { DownloadInfo } from "../types/download";

interface DownloadCardProps {
  download: DownloadInfo;
  onPause: (id: string) => void;
  onResume: (id: string) => void;
  onCancel: (id: string) => void;
  onOpenFile: (filename: string) => void;
  onOpenFolder: () => void;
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

function formatSpeed(bytesPerSec: number): string {
  if (bytesPerSec <= 0) return "--";
  return `${formatBytes(bytesPerSec)}/s`;
}

function formatETA(received: number, total: number, speed: number): string {
  if (speed <= 0 || total <= 0) return "--:--";
  const remaining = total - received;
  const seconds = Math.ceil(remaining / speed);
  const mins = Math.floor(seconds / 60);
  const secs = seconds % 60;
  return `${String(mins).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;
}

function getStatusColor(status: string): string {
  switch (status.toLowerCase()) {
    case "downloading":
      return "status-downloading";
    case "paused":
      return "status-paused";
    case "complete":
      return "status-complete";
    case "failed":
      return "status-failed";
    case "merging...":
      return "status-merging";
    default:
      return "status-pending";
  }
}

function getStatusIcon(status: string): string {
  switch (status.toLowerCase()) {
    case "downloading":
      return "\u2193";
    case "paused":
      return "\u23F8";
    case "complete":
      return "\u2713";
    case "failed":
      return "\u2717";
    case "merging...":
      return "\u2699";
    default:
      return "\u00B7";
  }
}

function DownloadCard({
  download,
  onPause,
  onResume,
  onCancel,
  onOpenFile,
  onOpenFolder,
}: DownloadCardProps) {
  const percent =
    download.total > 0
      ? Math.min((download.received / download.total) * 100, 100)
      : 0;

  const isActive =
    download.status.toLowerCase() === "downloading" ||
    download.status.toLowerCase() === "pending";
  const isPaused = download.status.toLowerCase() === "paused";
  const isComplete = download.status.toLowerCase() === "complete";
  const isFailed = download.status.toLowerCase() === "failed";

  return (
    <div className={`download-card ${isComplete ? "download-complete" : ""}`}>
      <div className="download-header">
        <span className="download-filename">{download.filename}</span>
        <span className={`download-status ${getStatusColor(download.status)}`}>
          {getStatusIcon(download.status)} {download.status}
        </span>
      </div>

      <div className="download-progress-section">
        <div className="progress-bar-container">
          <div
            className={`progress-bar-fill ${getStatusColor(download.status)}`}
            style={{ width: `${percent}%` }}
          />
        </div>
        <div className="download-stats">
          <span className="download-percent">{percent.toFixed(1)}%</span>
          <span className="download-speed">
            {isActive ? formatSpeed(download.speed) : "\u2014"}
          </span>
          <span className="download-size">
            {formatBytes(download.received)} / {formatBytes(download.total)}
          </span>
          <span className="download-eta">
            ETA {formatETA(download.received, download.total, download.speed)}
          </span>
        </div>
      </div>

      {download.error && (
        <div className="download-error">{download.error}</div>
      )}

      <div className="download-actions">
        {isActive && (
          <button
            className="btn btn-small btn-warning"
            onClick={() => onPause(download.id)}
          >
            Pause
          </button>
        )}
        {isPaused && (
          <button
            className="btn btn-small btn-success"
            onClick={() => onResume(download.id)}
          >
            Resume
          </button>
        )}
        {(isActive || isPaused) && (
          <button
            className="btn btn-small btn-danger"
            onClick={() => onCancel(download.id)}
          >
            Cancel
          </button>
        )}
        {isComplete && (
          <>
            <button
              className="btn btn-small btn-primary"
              onClick={() => onOpenFile(download.filename)}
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
      </div>
    </div>
  );
}

export default DownloadCard;
