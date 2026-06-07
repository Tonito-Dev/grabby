import React from "react";

function EmptyState() {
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
