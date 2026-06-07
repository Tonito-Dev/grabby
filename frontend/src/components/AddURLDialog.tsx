import React, { useState, useRef, useEffect } from "react";

interface AddURLDialogProps {
  onAdd: (url: string) => void;
  onClose: () => void;
}

function AddURLDialog({ onAdd, onClose }: AddURLDialogProps) {
  const [url, setUrl] = useState("");
  const [error, setError] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (url.trim() === "") {
      setError("URL cannot be empty");
      return;
    }
    onAdd(url.trim());
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === "Escape") {
      onClose();
    }
  };

  return (
    <div className="dialog-overlay" onClick={onClose}>
      <div className="dialog" onClick={(e) => e.stopPropagation()}>
        <div className="dialog-header">
          <h2>Add Download</h2>
        </div>
        <form onSubmit={handleSubmit}>
          <div className="dialog-content">
            <label htmlFor="url-input">Paste a URL to download:</label>
            <input
              ref={inputRef}
              id="url-input"
              type="text"
              className="dialog-input"
              placeholder="https://..."
              value={url}
              onChange={(e) => {
                setUrl(e.target.value);
                setError("");
              }}
              onKeyDown={handleKeyDown}
            />
            {error && <div className="dialog-error">{error}</div>}
          </div>
          <div className="dialog-actions">
            <button
              type="button"
              className="btn btn-secondary"
              onClick={onClose}
            >
              Cancel
            </button>
            <button type="submit" className="btn btn-primary">
              Download
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}

export default AddURLDialog;
