package queue

import (
	"testing"

	"github.com/Tonito-Dev/grabby/internal/downloader"
)

func TestAddWithBrowserReturnsExistingActiveURL(t *testing.T) {
	q := New(t.TempDir(), nil)

	firstID := q.addWithBrowser("https://example.com/file.zip", "file.zip", nil, 0, "", false)
	secondID := q.addWithBrowser("https://example.com/file.zip", "file.zip", nil, 0, "", false)

	if secondID != firstID {
		t.Fatalf("duplicate active URL returned new ID: got %q, want %q", secondID, firstID)
	}
	if got := len(q.Items()); got != 1 {
		t.Fatalf("duplicate active URL created %d items, want 1", got)
	}
}

func TestAddWithBrowserAttachesBrowserIDToExistingActiveURL(t *testing.T) {
	q := New(t.TempDir(), nil)

	id := q.addWithBrowser(" https://example.com/file.zip ", "file.zip", nil, 0, "", false)
	duplicateID := q.addWithBrowser("https://example.com/file.zip", "file.zip", nil, 42, "", false)

	if duplicateID != id {
		t.Fatalf("duplicate active URL returned new ID: got %q, want %q", duplicateID, id)
	}
	if got := q.FindByBrowserDownloadID(42); got != id {
		t.Fatalf("browser download ID was not attached: got %q, want %q", got, id)
	}
}

func TestAddWithBrowserAllowsReaddAfterTerminalStatus(t *testing.T) {
	q := New(t.TempDir(), nil)

	firstID := q.addWithBrowser("https://example.com/file.zip", "file.zip", nil, 0, "", false)
	q.onProgress(downloader.ProgressUpdate{
		ID:     firstID,
		Status: downloader.StatusComplete,
	})

	secondID := q.addWithBrowser("https://example.com/file.zip", "file.zip", nil, 0, "", false)
	if secondID == firstID {
		t.Fatalf("terminal URL returned old ID %q, want a new item", secondID)
	}
	if got := len(q.Items()); got != 2 {
		t.Fatalf("re-adding terminal URL left %d items, want 2", got)
	}
}
