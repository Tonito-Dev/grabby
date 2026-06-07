import React from "react";

interface HeaderProps {
  downloadCount: number;
  outputDir: string;
  onAddURL: () => void;
}

function Header({ downloadCount, outputDir, onAddURL }: HeaderProps) {
  return (
    <header className="header">
      <div className="header-top">
        <div className="header-title">
          <span className="header-icon">&#x2B07;</span>
          <h1>grabby</h1>
        </div>
        <div className="header-actions">
          <button className="btn btn-primary" onClick={onAddURL}>
            + Add URL
          </button>
        </div>
      </div>
      <div className="header-info">
        <span>{downloadCount} download(s)</span>
        <span className="header-separator">|</span>
        <span className="header-dir">{outputDir}</span>
      </div>
    </header>
  );
}

export default Header;
