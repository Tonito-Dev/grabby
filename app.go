package main

import (
	"context"
	"fmt"
	"os/exec"
	goruntime "runtime"

	"github.com/Tonito-Dev/grabby/internal/downloader"
	"github.com/Tonito-Dev/grabby/internal/queue"
	wailsruntime "github.com/wailsapp/wails/v2/pkg/runtime"
)

// App is the Wails-bound application struct.
type App struct {
	ctx       context.Context
	q         *queue.Queue
	outputDir string
}

// NewApp creates a new App.
func NewApp(q *queue.Queue, outputDir string) *App {
	return &App{
		q:         q,
		outputDir: outputDir,
	}
}

// startup is called when the app starts. Wires queue events to Wails events.
func (a *App) startup(ctx context.Context) {
	a.ctx = ctx

	// Wire queue events to emit Wails events to the frontend
	a.q.OnEvent = func(eventType string, data any) {
		switch eventType {
		case "added":
			if item, ok := data.(*queue.Item); ok {
				info := DownloadInfo{
					ID:       item.ID,
					Filename: item.Filename,
					URL:      item.URL,
					Received: item.Received,
					Total:    item.Total,
					Speed:    item.Speed,
					Status:   item.Status.String(),
					AddedAt:  item.AddedAt.UnixMilli(),
				}
				wailsruntime.EventsEmit(ctx, "download:added", info)
			}
		case "progress":
			if item, ok := data.(*queue.Item); ok {
				info := DownloadInfo{
					ID:       item.ID,
					Filename: item.Filename,
					URL:      item.URL,
					Received: item.Received,
					Total:    item.Total,
					Speed:    item.Speed,
					Status:   item.Status.String(),
					AddedAt:  item.AddedAt.UnixMilli(),
				}
				if item.Error != nil {
					info.Error = item.Error.Error()
				}
				wailsruntime.EventsEmit(ctx, "download:progress", info)
			}
		}
	}
}

// shutdown is called when the app shuts down.
func (a *App) shutdown(ctx context.Context) {
}

// AddDownload adds a new download by URL.
func (a *App) AddDownload(url string) error {
	if url == "" {
		return fmt.Errorf("URL cannot be empty")
	}
	a.q.Add(url, "", nil)
	return nil
}

// AddDownloadWithFormat adds a new download by URL and selected format.
func (a *App) AddDownloadWithFormat(url string, format string) error {
	if url == "" {
		return fmt.Errorf("URL cannot be empty")
	}
	a.q.AddWithFormat(url, "", nil, format)
	return nil
}

// GetVideoInfo fetches information about a video URL, including available formats and sizes.
func (a *App) GetVideoInfo(url string) (*downloader.VideoInfo, error) {
	if url == "" {
		return nil, fmt.Errorf("URL cannot be empty")
	}
	return downloader.GetVideoInfo(url)
}

// PauseDownload pauses the download with the given ID.
func (a *App) PauseDownload(id string) error {
	a.q.Pause(id)
	return nil
}

// ResumeDownload resumes the download with the given ID.
func (a *App) ResumeDownload(id string) error {
	a.q.Resume(id)
	return nil
}

// CancelDownload cancels the download with the given ID.
func (a *App) CancelDownload(id string) error {
	a.q.Cancel(id)
	return nil
}

// DownloadInfo is the JSON-safe representation of a download for the frontend.
type DownloadInfo struct {
	ID       string  `json:"id"`
	Filename string  `json:"filename"`
	URL      string  `json:"url"`
	Received int64   `json:"received"`
	Total    int64   `json:"total"`
	Speed    float64 `json:"speed"`
	Status   string  `json:"status"`
	AddedAt  int64   `json:"addedAt"`
	Error    string  `json:"error,omitempty"`
}

// GetDownloads returns all current downloads.
func (a *App) GetDownloads() []DownloadInfo {
	items := a.q.Items()
	out := make([]DownloadInfo, len(items))
	for i, item := range items {
		info := DownloadInfo{
			ID:       item.ID,
			Filename: item.Filename,
			URL:      item.URL,
			Received: item.Received,
			Total:    item.Total,
			Speed:    item.Speed,
			Status:   item.Status.String(),
			AddedAt:  item.AddedAt.UnixMilli(),
		}
		if item.Error != nil {
			info.Error = item.Error.Error()
		}
		out[i] = info
	}
	return out
}

// GetOutputDir returns the download output directory.
func (a *App) GetOutputDir() string {
	return a.outputDir
}

// OpenFile opens the given file path with the system default application.
func (a *App) OpenFile(path string) error {
	return openPath(path)
}

// OpenFolder opens the given folder in the system file manager.
func (a *App) OpenFolder(path string) error {
	return openPath(path)
}

func openPath(path string) error {
	var cmd string
	var args []string

	switch goruntime.GOOS {
	case "darwin":
		cmd = "open"
		args = []string{path}
	case "windows":
		cmd = "explorer"
		args = []string{path}
	default:
		cmd = "xdg-open"
		args = []string{path}
	}

	return exec.Command(cmd, args...).Start()
}

// GetPlatform returns the current OS platform.
func (a *App) GetPlatform() string {
	return "linux"
}

// IsYouTubeURL checks if a URL is a YouTube link.
func (a *App) IsYouTubeURL(url string) bool {
	return downloader.IsYouTubeURL(url)
}

// StatusToString converts a status int to string for the frontend.
func (a *App) StatusToString(status int) string {
	return downloader.Status(status).String()
}

// HistoryItem is the JSON-safe representation of a history entry.
type HistoryItem struct {
	ID          string `json:"id"`
	URL         string `json:"url"`
	Filename    string `json:"filename"`
	Status      string `json:"status"`
	TotalBytes  int64  `json:"totalBytes"`
	Error       string `json:"error,omitempty"`
	AddedAt     int64  `json:"addedAt"`
	CompletedAt int64  `json:"completedAt"`
}

// GetHistory returns all completed/failed downloads from history.
func (a *App) GetHistory() ([]HistoryItem, error) {
	items, err := a.q.History().GetAll()
	if err != nil {
		return nil, err
	}
	out := make([]HistoryItem, len(items))
	for i, item := range items {
		out[i] = HistoryItem{
			ID:          item.ID,
			URL:         item.URL,
			Filename:    item.Filename,
			Status:      item.Status,
			TotalBytes:  item.TotalBytes,
			Error:       item.Error,
			AddedAt:     item.AddedAt,
			CompletedAt: item.CompletedAt,
		}
	}
	return out, nil
}

// RemoveFromHistory removes a single entry from history.
func (a *App) RemoveFromHistory(id string) error {
	return a.q.History().Remove(id)
}

// ClearHistory removes all entries from history.
func (a *App) ClearHistory() error {
	return a.q.History().Clear()
}

// Redownload re-queues a download from its URL.
func (a *App) Redownload(url string) error {
	if url == "" {
		return fmt.Errorf("URL cannot be empty")
	}
	a.q.Add(url, "", nil)
	return nil
}

// Show brings the application window to the front.
func (a *App) Show() {
	if a.ctx != nil {
		wailsruntime.WindowShow(a.ctx)
		wailsruntime.WindowUnminimise(a.ctx)
	}
}

// Quit exits the application.
func (a *App) Quit() {
	if a.ctx != nil {
		wailsruntime.Quit(a.ctx)
	}
}

