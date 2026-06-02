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
// calling onProgress with updates as yt-dlp reports them.
func YTDownload(id, url, outputDir string, onProgress func(ProgressUpdate)) error {
	// Check yt-dlp is installed
	if _, err := exec.LookPath("yt-dlp"); err != nil {
		return fmt.Errorf("yt-dlp not found: install with 'pip install yt-dlp'")
	}

	outTemplate := outputDir + "/%(title)s.%(ext)s"

	cmd := exec.Command(
		"yt-dlp",
		"--newline",                      // one progress line per update
		"--progress",                     // show progress
		"-f", "bestvideo+bestaudio/best", // best quality
		"--merge-output-format", "mp4",
		"-o", outTemplate,
		url,
	)

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	cmd.Stderr = cmd.Stdout // merge stderr

	if err := cmd.Start(); err != nil {
		return err
	}

	// Parse yt-dlp progress output
	// Example line: [download]  45.3% of  123.45MiB at  1.23MiB/s ETA 00:30
	progressRe := regexp.MustCompile(`\[download\]\s+([\d.]+)%\s+of\s+([\d.]+)(MiB|GiB|KiB)`)

	scanner := bufio.NewScanner(stdout)
	for scanner.Scan() {
		line := scanner.Text()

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
			onProgress(ProgressUpdate{
				ID:       id,
				Received: received,
				Total:    totalBytes,
				Status:   StatusDownloading,
			})
		}
	}

	if err := cmd.Wait(); err != nil {
		return fmt.Errorf("yt-dlp error: %w", err)
	}

	onProgress(ProgressUpdate{
		ID:     id,
		Status: StatusComplete,
	})
	return nil
}
