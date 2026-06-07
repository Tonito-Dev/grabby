import React, { useState, useEffect, useCallback } from "react";
import { AddDownload, GetDownloads, PauseDownload, ResumeDownload, CancelDownload, OpenFile, OpenFolder, GetOutputDir } from "../wailsjs/go/main/App";
import { EventsOn } from "../wailsjs/runtime/runtime";
import { DownloadInfo } from "./types/download";
import Header from "./components/Header";
import DownloadList from "./components/DownloadList";
import AddURLDialog from "./components/AddURLDialog";
import EmptyState from "./components/EmptyState";
import "./App.css";

function App() {
  const [downloads, setDownloads] = useState<DownloadInfo[]>([]);
  const [showAddURL, setShowAddURL] = useState(false);
  const [outputDir, setOutputDir] = useState("");

  // Load initial downloads and output dir
  useEffect(() => {
    GetDownloads().then(setDownloads);
    GetOutputDir().then(setOutputDir);
  }, []);

  // Listen for real-time events from Go backend
  useEffect(() => {
    const unsub1 = EventsOn("download:added", (info: DownloadInfo) => {
      setDownloads((prev) => {
        const exists = prev.some((d) => d.id === info.id);
        if (exists) return prev;
        return [...prev, info];
      });
    });

    const unsub2 = EventsOn("download:progress", (info: DownloadInfo) => {
      setDownloads((prev) =>
        prev.map((d) => (d.id === info.id ? { ...d, ...info } : d))
      );
    });

    return () => {
      unsub1();
      unsub2();
    };
  }, []);

  const handleAddURL = useCallback(async (url: string) => {
    await AddDownload(url);
    setShowAddURL(false);
  }, []);

  const handlePause = useCallback(async (id: string) => {
    await PauseDownload(id);
  }, []);

  const handleResume = useCallback(async (id: string) => {
    await ResumeDownload(id);
  }, []);

  const handleCancel = useCallback(async (id: string) => {
    await CancelDownload(id);
  }, []);

  const handleOpenFile = useCallback(async (filename: string) => {
    await OpenFile(`${outputDir}/${filename}`);
  }, [outputDir]);

  const handleOpenFolder = useCallback(async () => {
    await OpenFolder(outputDir);
  }, [outputDir]);

  return (
    <div id="App">
      <Header
        downloadCount={downloads.length}
        outputDir={outputDir}
        onAddURL={() => setShowAddURL(true)}
      />

      {downloads.length === 0 ? (
        <EmptyState />
      ) : (
        <DownloadList
          downloads={downloads}
          onPause={handlePause}
          onResume={handleResume}
          onCancel={handleCancel}
          onOpenFile={handleOpenFile}
          onOpenFolder={handleOpenFolder}
        />
      )}

      {showAddURL && (
        <AddURLDialog
          onAdd={handleAddURL}
          onClose={() => setShowAddURL(false)}
        />
      )}
    </div>
  );
}

export default App;
