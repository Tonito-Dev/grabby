import React from "react";

interface EmptyStateProps {
  view: "active" | "history";
}

function EmptyState({ view }: EmptyStateProps) {
  if (view === "history") {
    return (
      <div className="empty-state">
        <div className="empty-state-icon">&#x1F4DC;</div>
        <h2>No download history</h2>
        <p>
          Completed and failed downloads will appear here.
        </p>
      </div>
    );
  }

  return (
    <div className="empty-state">
      <div className="empty-state-icon">&#x2B07;</div>
      <h2>No downloads yet</h2>
      <p>
        Click <strong>+ Add URL</strong> to start a download, or install the
        browser extension to intercept downloads automatically.
      </p>
      <div className="empty-state-hint">
        The browser extension connects to <code>ws://localhost:9614/ws</code>
      </div>
    </div>
  );
}

export default EmptyState;
