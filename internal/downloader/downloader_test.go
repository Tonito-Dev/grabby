package downloader

import (
	"bytes"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
)

func TestDownloadUsesAdvertisedRangeSupport(t *testing.T) {
	data := bytes.Repeat([]byte("range-data-"), 128)
	var rangeRequests atomic.Int64

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Accept-Ranges", "bytes")
		serveRangeTestData(t, w, r, data, true, &rangeRequests)
	}))
	defer server.Close()

	outDir := t.TempDir()
	dl := New("advertised", server.URL, "file.bin", outDir, nil)

	if err := dl.Start(func(ProgressUpdate) {}); err != nil {
		t.Fatalf("Start() error = %v", err)
	}

	assertDownloadedFile(t, filepath.Join(outDir, "file.bin"), data)
	if got := rangeRequests.Load(); got == 0 {
		t.Fatalf("range requests = %d, want > 0", got)
	}
}

func TestDownloadProbesRangeSupportWhenHeadDoesNotAdvertiseIt(t *testing.T) {
	data := bytes.Repeat([]byte("probe-data-"), 128)
	var rangeRequests atomic.Int64

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		serveRangeTestData(t, w, r, data, true, &rangeRequests)
	}))
	defer server.Close()

	outDir := t.TempDir()
	dl := New("probe", server.URL, "file.bin", outDir, nil)

	if err := dl.Start(func(ProgressUpdate) {}); err != nil {
		t.Fatalf("Start() error = %v", err)
	}

	assertDownloadedFile(t, filepath.Join(outDir, "file.bin"), data)
	if got := rangeRequests.Load(); got < 2 {
		t.Fatalf("range requests = %d, want probe plus chunk requests", got)
	}
}

func TestDownloadFallsBackToSingleStreamWithoutRangeSupport(t *testing.T) {
	data := bytes.Repeat([]byte("single-data-"), 128)
	var rangeRequests atomic.Int64

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", strconv.Itoa(len(data)))
		if r.Header.Get("Range") != "" {
			rangeRequests.Add(1)
		}
		_, _ = w.Write(data)
	}))
	defer server.Close()

	outDir := t.TempDir()
	dl := New("single", server.URL, "file.bin", outDir, nil)

	if err := dl.Start(func(ProgressUpdate) {}); err != nil {
		t.Fatalf("Start() error = %v", err)
	}

	assertDownloadedFile(t, filepath.Join(outDir, "file.bin"), data)
	if got := rangeRequests.Load(); got != 1 {
		t.Fatalf("range requests = %d, want only the support probe", got)
	}
}

func TestDownloadRejectsInvalidRangeResponses(t *testing.T) {
	data := bytes.Repeat([]byte("invalid-range-data-"), 128)

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Accept-Ranges", "bytes")
		w.Header().Set("Content-Length", strconv.Itoa(len(data)))
		_, _ = w.Write(data)
	}))
	defer server.Close()

	outDir := t.TempDir()
	dl := New("invalid", server.URL, "file.bin", outDir, nil)

	if err := dl.Start(func(ProgressUpdate) {}); err == nil {
		t.Fatal("Start() error = nil, want invalid range response error")
	}

	if _, err := os.Stat(filepath.Join(outDir, "file.bin")); !os.IsNotExist(err) {
		t.Fatalf("final file exists after invalid range response: stat error = %v", err)
	}
}

func serveRangeTestData(t *testing.T, w http.ResponseWriter, r *http.Request, data []byte, allowRange bool, rangeRequests *atomic.Int64) {
	t.Helper()

	w.Header().Set("Content-Length", strconv.Itoa(len(data)))
	rangeHeader := r.Header.Get("Range")
	if r.Method == http.MethodHead || rangeHeader == "" || !allowRange {
		_, _ = w.Write(data)
		return
	}

	rangeRequests.Add(1)
	start, end, err := parseTestRange(rangeHeader, len(data))
	if err != nil {
		http.Error(w, err.Error(), http.StatusRequestedRangeNotSatisfiable)
		return
	}

	w.Header().Set("Content-Length", strconv.Itoa(end-start+1))
	w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", start, end, len(data)))
	w.WriteHeader(http.StatusPartialContent)
	_, _ = w.Write(data[start : end+1])
}

func parseTestRange(value string, size int) (int, int, error) {
	const prefix = "bytes="
	if !strings.HasPrefix(value, prefix) {
		return 0, 0, fmt.Errorf("unsupported range %q", value)
	}
	parts := strings.Split(strings.TrimPrefix(value, prefix), "-")
	if len(parts) != 2 {
		return 0, 0, fmt.Errorf("unsupported range %q", value)
	}
	start, err := strconv.Atoi(parts[0])
	if err != nil {
		return 0, 0, err
	}
	end, err := strconv.Atoi(parts[1])
	if err != nil {
		return 0, 0, err
	}
	if start < 0 || end < start || end >= size {
		return 0, 0, fmt.Errorf("range outside data: %d-%d", start, end)
	}
	return start, end, nil
}

func assertDownloadedFile(t *testing.T, path string, want []byte) {
	t.Helper()

	got, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("ReadFile() error = %v", err)
	}
	if !bytes.Equal(got, want) {
		t.Fatalf("downloaded bytes mismatch: got %d bytes, want %d", len(got), len(want))
	}
}
