package queue

import (
	"fmt"
	"path/filepath"
	"sync"
	"time"

	"github.com/Tonito-Dev/grabby/internal/downloader"
	"github.com/Tonito-Dev/grabby/internal/history"
	"github.com/google/uuid"
)

// Item holds all state for a queued download.
type Item struct {
	ID                string
	URL               string
	Filename          string
	BrowserDownloadID int
	Total             int64
	Received          int64
	Speed             float64
	Status            downloader.Status
	Error             error
	AddedAt           time.Time
	completedFired    bool
}

// Queue manages all active and pending downloads.
type Queue struct {
	mu        sync.RWMutex
	items     map[string]*Item
	downloads map[string]*downloader.Download
	outputDir string
	history   *history.History

	// OnEvent is called with an event type and data to forward to the UI.
	// eventType: "added" or "progress"
	OnEvent func(eventType string, data any)

	// OnComplete is called once per download when it reaches a terminal state.
	OnComplete func(itemID string, browserDownloadID int)
}

// New creates a new Queue writing files to outputDir.
func New(outputDir string, hist *history.History) *Queue {
	return &Queue{
		items:     make(map[string]*Item),
		downloads: make(map[string]*downloader.Download),
		outputDir: outputDir,
		history:   hist,
	}
}

// Add enqueues a new download and starts it immediately.
func (q *Queue) Add(url, filename string, headers map[string]string) string {
	return q.AddWithBrowser(url, filename, headers, 0)
}

// AddWithBrowser is like Add but also records the chrome.downloads ID.
func (q *Queue) AddWithBrowser(url, filename string, headers map[string]string, browserDownloadID int) string {
	id := uuid.New().String()

	if filename == "" {
		filename = filenameFromURL(url)
	}

	item := &Item{
		ID:                id,
		URL:               url,
		Filename:          filename,
		BrowserDownloadID: browserDownloadID,
		Status:            downloader.StatusPending,
		AddedAt:           time.Now(),
	}

	dl := downloader.New(id, url, filename, q.outputDir, headers)

	q.mu.Lock()
	q.items[id] = item
	q.downloads[id] = dl
	q.mu.Unlock()

	if q.OnEvent != nil {
		q.OnEvent("added", item)
	}

	// Start download in goroutine
	go func() {
		var err error
		if downloader.IsYouTubeURL(url) {
			err = downloader.YTDownload(dl, q.onProgress)
		} else {
			err = dl.Start(q.onProgress)
		}
		if err != nil {
			q.onProgress(downloader.ProgressUpdate{
				ID:     id,
				Status: downloader.StatusFailed,
				Err:    err,
			})
		}
	}()

	return id
}

// FindByBrowserDownloadID returns the grabby item ID for an active
// download that matches the given browser download ID, or "" if none.
func (q *Queue) FindByBrowserDownloadID(browserID int) string {
	q.mu.RLock()
	defer q.mu.RUnlock()
	for _, item := range q.items {
		if item.BrowserDownloadID == browserID &&
			(item.Status == downloader.StatusPending || item.Status == downloader.StatusDownloading) {
			return item.ID
		}
	}
	return ""
}

// Pause pauses the download with the given id.
func (q *Queue) Pause(id string) {
	q.mu.RLock()
	dl, ok := q.downloads[id]
	q.mu.RUnlock()
	if ok {
		dl.Pause()
	}
}

// Resume resumes a paused download.
func (q *Queue) Resume(id string) {
	q.mu.RLock()
	dl, ok := q.downloads[id]
	q.mu.RUnlock()
	if ok {
		dl.Resume()
	}
}

// Cancel cancels a download.
func (q *Queue) Cancel(id string) {
	q.mu.RLock()
	dl, ok := q.downloads[id]
	q.mu.RUnlock()
	if ok {
		dl.Cancel()
	}
}

// Items returns a snapshot of all queue items.
func (q *Queue) Items() []Item {
	q.mu.RLock()
	defer q.mu.RUnlock()

	out := make([]Item, 0, len(q.items))
	for _, item := range q.items {
		out = append(out, *item)
	}
	return out
}

// History returns the history store.
func (q *Queue) History() *history.History {
	return q.history
}

// onProgress is called by the downloader goroutines.
func (q *Queue) onProgress(u downloader.ProgressUpdate) {
	q.mu.Lock()
	item, ok := q.items[u.ID]
	var browserID int
	var shouldFireComplete bool
	if ok {
		item.Received = u.Received
		if u.Total > 0 {
			item.Total = u.Total
		}
		item.Speed = u.Speed
		item.Status = u.Status
		item.Error = u.Err

		if (u.Status == downloader.StatusComplete || u.Status == downloader.StatusFailed) && !item.completedFired {
			item.completedFired = true
			browserID = item.BrowserDownloadID
			shouldFireComplete = true
		}
	}
	q.mu.Unlock()

	if q.OnEvent != nil {
		q.OnEvent("progress", item)
	}

	if shouldFireComplete && q.OnComplete != nil {
		q.OnComplete(u.ID, browserID)
	}

	// Save completed or failed downloads to history
	if shouldFireComplete && q.history != nil {
		q.mu.RLock()
		item, ok := q.items[u.ID]
		q.mu.RUnlock()
		if ok {
			errStr := ""
			if item.Error != nil {
				errStr = item.Error.Error()
			}
			q.history.Save(&history.HistoryItem{
				ID:          item.ID,
				URL:         item.URL,
				Filename:    item.Filename,
				Status:      item.Status.String(),
				TotalBytes:  item.Total,
				Error:       errStr,
				AddedAt:     item.AddedAt.UnixMilli(),
				CompletedAt: history.NowMillis(),
			})
		}
	}
}

func filenameFromURL(url string) string {
	base := filepath.Base(url)
	// Strip query string
	for i, c := range base {
		if c == '?' || c == '#' {
			base = base[:i]
			break
		}
	}
	if base == "" || base == "." || base == "/" {
		return fmt.Sprintf("download-%d", time.Now().Unix())
	}
	return base
}
