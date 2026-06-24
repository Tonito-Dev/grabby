package downloader

import "testing"

func TestYtdlpArgsEnableConcurrentFragments(t *testing.T) {
	dl := New("youtube", "https://www.youtube.com/watch?v=test", "/tmp", t.TempDir(), nil)

	args := ytdlpArgs(dl)
	if !hasAdjacentArgs(args, "--concurrent-fragments", "8") {
		t.Fatalf("yt-dlp args missing concurrent fragments setting: %v", args)
	}
}

func hasAdjacentArgs(args []string, key, value string) bool {
	for i := 0; i < len(args)-1; i++ {
		if args[i] == key && args[i+1] == value {
			return true
		}
	}
	return false
}
