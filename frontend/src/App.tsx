import React, { useState, useEffect, useCallback } from "react";
import {
  AddDownload,
  AddDownloadWithFormat,
  GetDownloads,
  PauseDownload,
  ResumeDownload,
  CancelDownload,
  OpenFile,
  OpenFolder,
  GetOutputDir,
  GetHistory,
  RemoveFromHistory,
  Redownload,
  Quit,
} from "../wailsjs/go/main/App";
import { EventsOn } from "../wailsjs/runtime/runtime";
import { DownloadInfo, HistoryItem, ViewFilter } from "./types/download";
import Header from "./components/Header";
import DownloadList from "./components/DownloadList";
import HistoryList from "./components/HistoryList";
import AddURLDialog from "./components/AddURLDialog";
import EmptyState from "./components/EmptyState";
import "./App.css";

function App() {
  const [downloads, setDownloads] = useState<DownloadInfo[]>([]);
  const [history, setHistory] = useState<HistoryItem[]>([]);
  const [viewFilter, setViewFilter] = useState<ViewFilter>("active");
  const [showAddURL, setShowAddURL] = useState(false);
  const [outputDir, setOutputDir] = useState("");

  // Load initial downloads and output dir
  useEffect(() => {
    GetDownloads().then(setDownloads);
    GetOutputDir().then(setOutputDir);
  }, []);

  // Load history when switching to history view
  useEffect(() => {
    if (viewFilter === "history") {
      GetHistory().then(setHistory);
    }
  }, [viewFilter]);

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

  const handleAddURL = useCallback(async (url: string, formatId?: string) => {
    if (formatId) {
      await AddDownloadWithFormat(url, formatId);
    } else {
      await AddDownload(url);
    }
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

  const handleOpenFile = useCallback(
    async (filename: string) => {
      await OpenFile(`${outputDir}/${filename}`);
    },
    [outputDir]
  );

  const handleOpenFolder = useCallback(async () => {
    await OpenFolder(outputDir);
  }, [outputDir]);

  const handleRemoveHistory = useCallback(async (id: string) => {
    await RemoveFromHistory(id);
    setHistory((prev) => prev.filter((h) => h.id !== id));
  }, []);

  const handleRedownload = useCallback(async (url: string) => {
    await Redownload(url);
    setViewFilter("active");
  }, []);

  const handleQuit = useCallback(async () => {
    await Quit();
  }, []);

  const activeCount = downloads.filter(
    (d) =>
      d.status !== "Complete" && d.status !== "Failed"
  ).length;

  return (
    <div id="App">
      <Header
        downloadCount={activeCount}
        historyCount={history.length}
        outputDir={outputDir}
        viewFilter={viewFilter}
        onAddURL={() => setShowAddURL(true)}
        onFilterChange={setViewFilter}
        onQuit={handleQuit}
      />

      {viewFilter === "active" ? (
        downloads.length === 0 ? (
          <EmptyState view="active" />
        ) : (
          <DownloadList
            downloads={downloads}
            onPause={handlePause}
            onResume={handleResume}
            onCancel={handleCancel}
            onOpenFile={handleOpenFile}
            onOpenFolder={handleOpenFolder}
          />
        )
      ) : history.length === 0 ? (
        <EmptyState view="history" />
      ) : (
        <HistoryList
          history={history}
          onOpenFile={handleOpenFile}
          onOpenFolder={handleOpenFolder}
          onRemove={handleRemoveHistory}
          onRedownload={handleRedownload}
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
