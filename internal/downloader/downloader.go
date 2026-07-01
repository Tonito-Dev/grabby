package downloader

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	defaultChunks  = 16
	copyBufferSize = 256 * 1024
)

// Status represents the current state of a download.
type Status int

const (
	StatusPending Status = iota
	StatusDownloading
	StatusPaused
	StatusMerging
	StatusComplete
	StatusFailed
)

func (s Status) String() string {
	switch s {
	case StatusPending:
		return "Pending"
	case StatusDownloading:
		return "Downloading"
	case StatusPaused:
		return "Paused"
	case StatusMerging:
		return "Merging..."
	case StatusComplete:
		return "Complete"
	case StatusFailed:
		return "Failed"
	default:
		return "Unknown"
	}
}

// ProgressUpdate is sent to the caller on each progress tick.
type ProgressUpdate struct {
	ID       string
	Received int64
	Total    int64
	Speed    float64 // bytes per second
	Status   Status
	Err      error
}

// Download represents a single file download.
type Download struct {
	ID        string
	URL       string
	Filename  string
	Format    string
	Headers   map[string]string
	OutputDir string
	Chunks    int

	Total    int64
	received atomic.Int64
	Status   Status
	Error    error

	pauseCh  chan struct{}
	resumeCh chan struct{}
	cancelCh chan struct{}
}

// New creates a new Download.
func New(id, url, filename, outputDir string, headers map[string]string) *Download {
	return &Download{
		ID:        id,
		URL:       url,
		Filename:  filename,
		Headers:   headers,
		OutputDir: outputDir,
		Chunks:    defaultChunks,
		pauseCh:   make(chan struct{}, 1),
		resumeCh:  make(chan struct{}, 1),
		cancelCh:  make(chan struct{}, 1),
	}
}

// Pause signals the download to pause.
func (d *Download) Pause() { d.pauseCh <- struct{}{} }

// Resume signals a paused download to continue.
func (d *Download) Resume() { d.resumeCh <- struct{}{} }

// Cancel signals the download to stop.
func (d *Download) Cancel() { d.cancelCh <- struct{}{} }

// Received returns bytes downloaded so far (thread-safe).
func (d *Download) Received() int64 { return d.received.Load() }

// Start begins the download, calling onProgress periodically.
func (d *Download) Start(onProgress func(ProgressUpdate)) error {
	d.Status = StatusDownloading
	maxConnections := defaultChunks
	if d.Chunks > maxConnections {
		maxConnections = d.Chunks
	}

	client := &http.Client{
		Transport: &http.Transport{
			ResponseHeaderTimeout: 30 * time.Second,
			IdleConnTimeout:       90 * time.Second,
			MaxIdleConns:          100,
			MaxIdleConnsPerHost:   maxConnections,
			MaxConnsPerHost:       maxConnections + 2,
		},
	}
	req, err := http.NewRequest("HEAD", d.URL, nil)
	if err != nil {
		return d.fail(err, onProgress)
	}
	for k, v := range d.Headers {
		req.Header.Set(k, v)
	}

	resp, err := client.Do(req)
	if err != nil {
		return d.fail(err, onProgress)
	}
	resp.Body.Close()

	d.Total = resp.ContentLength
	acceptsRanges := resp.Header.Get("Accept-Ranges") == "bytes"
	if !acceptsRanges {
		acceptsRanges = d.probeRangeSupport(client)
	}

	if acceptsRanges && d.Total > 0 && d.Chunks > 1 {
		err = d.downloadChunked(client, onProgress)
	} else {
		err = d.downloadSingle(client, onProgress)
	}

	if err != nil {
		return d.fail(err, onProgress)
	}

	d.Status = StatusComplete
	onProgress(d.progress())
	return nil
}

// probeRangeSupport checks for range support when HEAD does not advertise it.
func (d *Download) probeRangeSupport(client *http.Client) bool {
	req, err := http.NewRequest("GET", d.URL, nil)
	if err != nil {
		return false
	}
	for k, v := range d.Headers {
		req.Header.Set(k, v)
	}
	req.Header.Set("Range", "bytes=0-0")

	resp, err := client.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusPartialContent {
		return false
	}
	if total := totalFromContentRange(resp.Header.Get("Content-Range")); total > 0 {
		d.Total = total
	}
	return true
}

func totalFromContentRange(value string) int64 {
	_, after, ok := strings.Cut(value, "/")
	if !ok || after == "*" {
		return 0
	}
	total, err := strconv.ParseInt(after, 10, 64)
	if err != nil {
		return 0
	}
	return total
}

// downloadSingle streams the full file in one connection.
func (d *Download) downloadSingle(client *http.Client, onProgress func(ProgressUpdate)) error {
	req, _ := http.NewRequest("GET", d.URL, nil)
	for k, v := range d.Headers {
		req.Header.Set(k, v)
	}

	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		return fmt.Errorf("download failed: HTTP %d", resp.StatusCode)
	}

	outPath := filepath.Join(d.OutputDir, d.Filename)
	f, err := os.Create(outPath)
	if err != nil {
		return err
	}
	defer f.Close()

	return d.copyWithProgress(resp.Body, f, onProgress)
}

// downloadChunked fetches the file in parallel byte-range chunks.
func (d *Download) downloadChunked(client *http.Client, onProgress func(ProgressUpdate)) error {
	chunks := d.effectiveChunks()
	chunkSize := d.Total / int64(chunks)
	tmpFiles := make([]string, chunks)
	errs := make([]error, chunks)
	var wg sync.WaitGroup

	for i := 0; i < chunks; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			start := int64(i) * chunkSize
			end := start + chunkSize - 1
			if i == chunks-1 {
				end = d.Total - 1
			}
			tmpPath := filepath.Join(d.OutputDir, fmt.Sprintf(".%s.part%d", d.ID, i))
			tmpFiles[i] = tmpPath
			errs[i] = d.downloadRange(client, start, end, tmpPath, onProgress)
		}(i)
	}

	wg.Wait()

	for _, err := range errs {
		if err != nil {
			for _, tmpFile := range tmpFiles {
				_ = os.Remove(tmpFile)
			}
			return err
		}
	}

	d.Status = StatusMerging
	onProgress(d.progress())
	return d.mergeChunks(tmpFiles)
}

func (d *Download) effectiveChunks() int {
	if d.Total <= 1 {
		return 1
	}
	if int64(d.Chunks) > d.Total {
		return int(d.Total)
	}
	return d.Chunks
}

// downloadRange fetches a byte range and writes to a temp file.
func (d *Download) downloadRange(client *http.Client, start, end int64, tmpPath string, onProgress func(ProgressUpdate)) error {
	req, _ := http.NewRequest("GET", d.URL, nil)
	for k, v := range d.Headers {
		req.Header.Set(k, v)
	}
	req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", start, end))

	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusPartialContent {
		return fmt.Errorf("range request failed for bytes %d-%d: HTTP %d", start, end, resp.StatusCode)
	}

	f, err := os.Create(tmpPath)
	if err != nil {
		return err
	}
	defer f.Close()

	return d.copyWithProgress(resp.Body, f, onProgress)
}

// copyWithProgress reads from src and writes to dst, updating progress.
func (d *Download) copyWithProgress(src io.Reader, dst io.Writer, onProgress func(ProgressUpdate)) error {
	buf := make([]byte, copyBufferSize)
	ticker := time.NewTicker(200 * time.Millisecond)
	defer ticker.Stop()

	var lastReceived int64
	lastTime := time.Now()

	for {
		// Check for cancel
		select {
		case <-d.cancelCh:
			return fmt.Errorf("cancelled")
		default:
		}

		// Check for pause
		select {
		case <-d.pauseCh:
			d.Status = StatusPaused
			onProgress(d.progress())
			<-d.resumeCh
			d.Status = StatusDownloading
		default:
		}

		n, err := src.Read(buf)
		if n > 0 {
			if _, werr := dst.Write(buf[:n]); werr != nil {
				return werr
			}
			d.received.Add(int64(n))
		}

		// Emit progress on ticker
		select {
		case <-ticker.C:
			now := time.Now()
			elapsed := now.Sub(lastTime).Seconds()
			current := d.received.Load()
			speed := float64(current-lastReceived) / elapsed
			lastReceived = current
			lastTime = now

			p := d.progress()
			p.Speed = speed
			onProgress(p)
		default:
		}

		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
	}
}

// mergeChunks concatenates temp part files into the final output file.
func (d *Download) mergeChunks(parts []string) error {
	outPath := filepath.Join(d.OutputDir, d.Filename)
	out, err := os.Create(outPath)
	if err != nil {
		return err
	}
	defer out.Close()

	for _, part := range parts {
		f, err := os.Open(part)
		if err != nil {
			return err
		}
		_, err = io.Copy(out, f)
		f.Close()
		if err != nil {
			return err
		}
		os.Remove(part)
	}
	return nil
}

func (d *Download) fail(err error, onProgress func(ProgressUpdate)) error {
	d.Status = StatusFailed
	d.Error = err
	p := d.progress()
	p.Err = err
	onProgress(p)
	return err
}

func (d *Download) progress() ProgressUpdate {
	return ProgressUpdate{
		ID:       d.ID,
		Received: d.received.Load(),
		Total:    d.Total,
		Status:   d.Status,
	}
}
