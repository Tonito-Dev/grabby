package downloader

import (
	"bufio"
	"fmt"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
)

// IsYouTubeURL returns true if the URL is a YouTube video URL.
func IsYouTubeURL(url string) bool {
	patterns := []string{
		"youtube.com/watch",
		"youtu.be/",
		"youtube.com/shorts/",
		"youtube.com/embed/",
	}
	for _, p := range patterns {
		if strings.Contains(url, p) {
			return true
		}
	}
	return false
}

// YTDownload runs yt-dlp to download a YouTube video,
// supporting pause (kill + resume) and cancel via the Download struct channels.
func YTDownload(dl *Download, onProgress func(ProgressUpdate)) error {
	if _, err := exec.LookPath("yt-dlp"); err != nil {
		return fmt.Errorf("yt-dlp not found: install with 'pip install yt-dlp'")
	}

	dl.Status = StatusDownloading
	onProgress(dl.progress())

	for {
		err := runYtdlp(dl, onProgress)
		if err == nil {
			return nil
		}
		if err.Error() == "cancelled" {
			return err
		}
		if err.Error() == "paused" {
			// Wait for resume signal before restarting
			<-dl.resumeCh
			dl.Status = StatusDownloading
			continue
		}
		return err
	}
}

// runYtdlp starts a single yt-dlp process and blocks until it finishes,
// is paused, or is cancelled.
func runYtdlp(dl *Download, onProgress func(ProgressUpdate)) error {
	cmd := exec.Command("yt-dlp", ytdlpArgs(dl)...)

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	cmd.Stderr = cmd.Stdout

	if err := cmd.Start(); err != nil {
		return err
	}

	done := make(chan error, 1)
	go func() {
		done <- cmd.Wait()
	}()

	progressRe := regexp.MustCompile(`\[download\]\s+([\d.]+)%\s+of\s+([\d.]+)(MiB|GiB|KiB)`)

	scanner := bufio.NewScanner(stdout)
	for scanner.Scan() {
		line := scanner.Text()

		select {
		case <-dl.cancelCh:
			_ = cmd.Process.Kill()
			<-done
			return fmt.Errorf("cancelled")
		case <-dl.pauseCh:
			_ = cmd.Process.Kill()
			<-done
			dl.Status = StatusPaused
			onProgress(dl.progress())
			return fmt.Errorf("paused")
		default:
		}

		if m := progressRe.FindStringSubmatch(line); m != nil {
			pct, _ := strconv.ParseFloat(m[1], 64)
			size, _ := strconv.ParseFloat(m[2], 64)
			unit := m[3]

			var totalBytes int64
			switch unit {
			case "KiB":
				totalBytes = int64(size * 1024)
			case "MiB":
				totalBytes = int64(size * 1024 * 1024)
			case "GiB":
				totalBytes = int64(size * 1024 * 1024 * 1024)
			}

			received := int64(float64(totalBytes) * pct / 100)
			dl.received.Store(received)
			onProgress(ProgressUpdate{
				ID:       dl.ID,
				Received: received,
				Total:    totalBytes,
				Status:   StatusDownloading,
			})
		}
	}

	// Check for cancel/pause one more time after scanner ends
	select {
	case <-dl.cancelCh:
		_ = cmd.Process.Kill()
		<-done
		return fmt.Errorf("cancelled")
	case <-dl.pauseCh:
		_ = cmd.Process.Kill()
		<-done
		dl.Status = StatusPaused
		onProgress(dl.progress())
		return fmt.Errorf("paused")
	default:
	}

	if err := <-done; err != nil {
		return fmt.Errorf("yt-dlp error: %w", err)
	}

	onProgress(ProgressUpdate{
		ID:     dl.ID,
		Status: StatusComplete,
	})
	return nil
}

func ytdlpArgs(dl *Download) []string {
	outTemplate := dl.OutputDir + "/%(title)s.%(ext)s"
	format := "bestvideo+bestaudio/best"
	if dl.Format != "" {
		format = dl.Format
	}
	return []string{
		"--newline",
		"--progress",
		"--concurrent-fragments", "8",
		"-f", format,
		"--merge-output-format", "mp4",
		"-o", outTemplate,
		dl.URL,
	}
}
