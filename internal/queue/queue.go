package queue

import (
	"fmt"
	"path/filepath"
	"sync"
	"time"

	"github.com/Tonito-Dev/grabby/internal/downloader"
	tea "github.com/charmbracelet/bubbletea"
	"github.com/google/uuid"
)

// Item holds all state for a queued download, used by the TUI.
type Item struct {
	ID       string
	URL      string
	Filename string
	Total    int64
	Received int64
	Speed    float64
	Status   downloader.Status
	Error    error
	AddedAt  time.Time
}

// ProgressMsg is sent into Bubble Tea when a download progresses.
type ProgressMsg struct {
	ID       string
	Received int64
	Total    int64
	Speed    float64
	Status   downloader.Status
	Err      error
}

// AddedMsg is sent into Bubble Tea when a new download is queued.
type AddedMsg struct {
	Item Item
}

// Queue manages all active and pending downloads.
type Queue struct {
	mu        sync.RWMutex
	items     map[string]*Item
	downloads map[string]*downloader.Download
	outputDir string

	// OnEvent is called with Bubble Tea messages to forward to the TUI.
	OnEvent func(tea.Msg)
}

// New creates a new Queue writing files to outputDir.
func New(outputDir string) *Queue {
	return &Queue{
		items:     make(map[string]*Item),
		downloads: make(map[string]*downloader.Download),
		outputDir: outputDir,
	}
}

// Add enqueues a new download and starts it immediately.
func (q *Queue) Add(url, filename string, headers map[string]string) string {
	id := uuid.New().String()

	if filename == "" {
		filename = filenameFromURL(url)
	}

	item := &Item{
		ID:       id,
		URL:      url,
		Filename: filename,
		Status:   downloader.StatusPending,
		AddedAt:  time.Now(),
	}

	dl := downloader.New(id, url, filename, q.outputDir, headers)

	q.mu.Lock()
	q.items[id] = item
	q.downloads[id] = dl
	q.mu.Unlock()

	if q.OnEvent != nil {
		q.OnEvent(AddedMsg{Item: *item})
	}

	// Start download in goroutine
	go func() {
		var err error
		if downloader.IsYouTubeURL(url) {
			err = downloader.YTDownload(id, url, q.outputDir, q.onProgress)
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

// Items returns a snapshot of all queue items (safe for TUI reads).
func (q *Queue) Items() []Item {
	q.mu.RLock()
	defer q.mu.RUnlock()

	out := make([]Item, 0, len(q.items))
	for _, item := range q.items {
		out = append(out, *item)
	}
	return out
}

// onProgress is called by the downloader goroutines.
func (q *Queue) onProgress(u downloader.ProgressUpdate) {
	q.mu.Lock()
	item, ok := q.items[u.ID]
	if ok {
		item.Received = u.Received
		if u.Total > 0 {
			item.Total = u.Total
		}
		item.Speed = u.Speed
		item.Status = u.Status
		item.Error = u.Err
	}
	q.mu.Unlock()

	if q.OnEvent != nil {
		q.OnEvent(ProgressMsg{
			ID:       u.ID,
			Received: u.Received,
			Total:    u.Total,
			Speed:    u.Speed,
			Status:   u.Status,
			Err:      u.Err,
		})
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
