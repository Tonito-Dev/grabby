import React from "react";
import { ViewFilter } from "../types/download";

interface HeaderProps {
  downloadCount: number;
  historyCount: number;
  outputDir: string;
  viewFilter: ViewFilter;
  onAddURL: () => void;
  onFilterChange: (filter: ViewFilter) => void;
  onQuit: () => void;
}

function Header({
  downloadCount,
  historyCount,
  outputDir,
  viewFilter,
  onAddURL,
  onFilterChange,
  onQuit,
}: HeaderProps) {
  return (
    <header className="header">
      <div className="header-top">
        <div className="header-title">
          <span className="header-icon">&#x2B07;</span>
          <h1>grabby</h1>
        </div>
        <div className="header-actions">
          <div className="view-toggle">
            <button
              className={`toggle-btn ${viewFilter === "active" ? "toggle-active" : ""}`}
              onClick={() => onFilterChange("active")}
            >
              Active ({downloadCount})
            </button>
            <button
              className={`toggle-btn ${viewFilter === "history" ? "toggle-active" : ""}`}
              onClick={() => onFilterChange("history")}
            >
              History ({historyCount})
            </button>
          </div>
          <button className="btn btn-primary" onClick={onAddURL}>
            + Add URL
          </button>
          <button className="btn btn-danger" onClick={onQuit} title="Exit Application completely">
            Quit
          </button>
        </div>
      </div>
      <div className="header-info">
        <span className="header-dir">{outputDir}</span>
      </div>
    </header>
  );
}

export default Header;
