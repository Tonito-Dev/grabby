import React, { useState, useRef, useEffect } from "react";
import { GetVideoInfo } from "../../wailsjs/go/main/App";
import { downloader } from "../../wailsjs/go/models";

interface AddURLDialogProps {
  onAdd: (url: string, formatId?: string) => void;
  onClose: () => void;
}

type Step = "input" | "loading" | "quality";

function AddURLDialog({ onAdd, onClose }: AddURLDialogProps) {
  const [step, setStep] = useState<Step>("input");
  const [url, setUrl] = useState("");
  const [error, setError] = useState("");
  const [videoInfo, setVideoInfo] = useState<downloader.VideoInfo | null>(null);
  const [selectedOption, setSelectedOption] = useState<downloader.VideoQualityOption | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (step === "input") {
      inputRef.current?.focus();
    }
  }, [step]);

  const handleAnalyze = async (e: React.FormEvent) => {
    e.preventDefault();
    if (url.trim() === "") {
      setError("URL cannot be empty");
      return;
    }

    setStep("loading");
    setError("");

    try {
      const info = await GetVideoInfo(url.trim());
      setVideoInfo(info);
      if (info.options && info.options.length > 0) {
        setSelectedOption(info.options[0]);
      }
      setStep("quality");
    } catch (err: any) {
      setError(err?.toString() || "Failed to analyze URL");
      setStep("input");
    }
  };

  const handleDownload = () => {
    if (step === "quality" && videoInfo) {
      onAdd(url.trim(), selectedOption?.formatId || "");
    }
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === "Escape") {
      onClose();
    }
  };

  const formatDuration = (seconds: number): string => {
    if (!seconds || seconds <= 0) return "";
    const hrs = Math.floor(seconds / 3600);
    const mins = Math.floor((seconds % 3600) / 60);
    const secs = Math.floor(seconds % 60);

    if (hrs > 0) {
      return `${hrs}:${mins.toString().padStart(2, "0")}:${secs.toString().padStart(2, "0")}`;
    }
    return `${mins}:${secs.toString().padStart(2, "0")}`;
  };

  const formatSize = (sizeMb: number): string => {
    if (sizeMb === undefined || sizeMb === null || sizeMb < 0) {
      return "-- MB";
    }
    return `${sizeMb.toFixed(1)} MB`;
  };

  return (
    <div className="dialog-overlay" onClick={onClose}>
      <div
        className="dialog"
        style={{ width: step === "quality" ? "540px" : "480px", transition: "width 0.2s ease" }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="dialog-header">
          <h2>{step === "quality" ? "Choose Quality" : "Add Download"}</h2>
        </div>

        {step === "input" && (
          <form onSubmit={handleAnalyze}>
            <div className="dialog-content">
              <label htmlFor="url-input">Paste a video or file URL to download:</label>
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
                Next
              </button>
            </div>
          </form>
        )}

        {step === "loading" && (
          <div className="dialog-content dialog-loading">
            <div className="spinner"></div>
            <div className="loading-text">Analyzing video URL and fetching sizes...</div>
          </div>
        )}

        {step === "quality" && videoInfo && (
          <div>
            <div className="dialog-content">
              {/* Video Preview Card */}
              <div className="video-preview">
                {videoInfo.thumbnail && (
                  <div className="video-thumbnail-container">
                    <img
                      className="video-thumbnail"
                      src={videoInfo.thumbnail}
                      alt={videoInfo.title}
                    />
                    {videoInfo.duration > 0 && (
                      <div className="video-duration-badge">
                        {formatDuration(videoInfo.duration)}
                      </div>
                    )}
                  </div>
                )}
                <div className="video-info-text">
                  <div className="video-title" title={videoInfo.title}>
                    {videoInfo.title}
                  </div>
                  <div className="video-source">
                    {videoInfo.isVideoSite ? "Video Platform" : "Direct Download"}
                  </div>
                </div>
              </div>

              {/* Quality Selection List */}
              <label style={{ marginBottom: "12px", display: "block" }}>
                Select download quality:
              </label>
              <div className="quality-options-list">
                {videoInfo.options && videoInfo.options.map((option) => (
                  <div
                    key={option.formatId}
                    className={`quality-option-item ${
                      selectedOption?.formatId === option.formatId ? "selected" : ""
                    }`}
                    onClick={() => setSelectedOption(option)}
                  >
                    <div className="quality-option-left">
                      <div className="quality-radio">
                        <div className="quality-radio-inner"></div>
                      </div>
                      <div className="quality-label">{option.quality}</div>
                      <div className="quality-badge">{option.extension}</div>
                    </div>
                    <div className="quality-option-right">
                      {!option.isAudioOnly && option.resolution !== "Original" && (
                        <div className="quality-resolution">
                          {option.resolution}
                          {option.fps > 30 ? ` (${option.fps}fps)` : ""}
                        </div>
                      )}
                      <div className="quality-size">
                        {formatSize(option.sizeMb)}
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            </div>

            <div className="dialog-actions">
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setStep("input")}
              >
                Back
              </button>
              <button
                type="button"
                className="btn btn-primary"
                onClick={handleDownload}
              >
                Download
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}

export default AddURLDialog;
