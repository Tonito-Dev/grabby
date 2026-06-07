import React from "react";
import { DownloadInfo } from "../types/download";
import DownloadCard from "./DownloadCard";

interface DownloadListProps {
  downloads: DownloadInfo[];
  onPause: (id: string) => void;
  onResume: (id: string) => void;
  onCancel: (id: string) => void;
  onOpenFile: (filename: string) => void;
  onOpenFolder: () => void;
}

function DownloadList({
  downloads,
  onPause,
  onResume,
  onCancel,
  onOpenFile,
  onOpenFolder,
}: DownloadListProps) {
  // Sort by AddedAt (newest first)
  const sorted = [...downloads].sort((a, b) => b.addedAt - a.addedAt);

  return (
    <div className="download-list">
      {sorted.map((dl) => (
        <DownloadCard
          key={dl.id}
          download={dl}
          onPause={onPause}
          onResume={onResume}
          onCancel={onCancel}
          onOpenFile={onOpenFile}
          onOpenFolder={onOpenFolder}
        />
      ))}
    </div>
  );
}

export default DownloadList;
