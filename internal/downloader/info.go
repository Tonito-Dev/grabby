package downloader

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

type VideoQualityOption struct {
	FormatID    string  `json:"formatId"`
	Quality     string  `json:"quality"`
	SizeMB      float64 `json:"sizeMb"`
	Extension   string  `json:"extension"`
	Resolution  string  `json:"resolution"`
	FPS         int     `json:"fps"`
	IsAudioOnly bool    `json:"isAudioOnly"`
}

type VideoInfo struct {
	Title       string               `json:"title"`
	Thumbnail   string               `json:"thumbnail"`
	Duration    int                  `json:"duration"` // in seconds
	Options     []VideoQualityOption `json:"options"`
	IsVideoSite bool                 `json:"isVideoSite"`
}

type YtDlpFormat struct {
	FormatID       string  `json:"format_id"`
	Ext            string  `json:"ext"`
	Resolution     string  `json:"resolution"`
	Filesize       int64   `json:"filesize"`
	FilesizeApprox int64   `json:"filesize_approx"`
	Vcodec         string  `json:"vcodec"`
	Acodec         string  `json:"acodec"`
	Height         int     `json:"height"`
	Width          int     `json:"width"`
	FPS            int     `json:"fps"`
	FormatNote     string  `json:"format_note"`
}

func (f *YtDlpFormat) Size() int64 {
	if f.Filesize > 0 {
		return f.Filesize
	}
	return f.FilesizeApprox
}

type YtDlpResult struct {
	Title     string        `json:"title"`
	Thumbnail string        `json:"thumbnail"`
	Duration  float64       `json:"duration"`
	Formats   []YtDlpFormat `json:"formats"`
}

// GetVideoInfo runs yt-dlp to get available qualities and sizes.
// If it fails or the URL is a direct link, it falls back to a HEAD request.
func GetVideoInfo(url string) (*VideoInfo, error) {
	if _, err := exec.LookPath("yt-dlp"); err == nil {
		cmd := exec.Command("yt-dlp", "-j", "--no-warnings", "--no-playlist", url)
		output, err := cmd.Output()
		if err == nil {
			var result YtDlpResult
			if err := json.Unmarshal(output, &result); err == nil && len(result.Formats) > 0 {
				info := &VideoInfo{
					Title:       result.Title,
					Thumbnail:   result.Thumbnail,
					Duration:    int(result.Duration),
					IsVideoSite: true,
				}
				info.Options = parseYtDlpFormats(result.Formats)
				return info, nil
			}
		}
	}

	// Fallback for direct download or unsupported URLs
	client := &http.Client{Timeout: 10 * time.Second}
	req, err := http.NewRequest("HEAD", url, nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		// Try GET if HEAD fails
		req, err = http.NewRequest("GET", url, nil)
		if err != nil {
			return nil, err
		}
		resp, err = client.Do(req)
		if err != nil {
			return nil, err
		}
		resp.Body.Close()
	} else {
		resp.Body.Close()
	}

	sizeBytes := resp.ContentLength
	contentType := resp.Header.Get("Content-Type")

	filename := filenameFromURL(url)
	ext := filepath.Ext(filename)
	if ext != "" {
		ext = strings.TrimPrefix(ext, ".")
	} else if contentType != "" {
		parts := strings.Split(contentType, "/")
		if len(parts) == 2 {
			ext = parts[1]
			if strings.Contains(ext, ";") {
				ext = strings.Split(ext, ";")[0]
			}
			ext = strings.TrimSpace(ext)
		}
	}
	if ext == "" {
		ext = "bin"
	}

	sizeMB := float64(sizeBytes) / (1024 * 1024)
	if sizeBytes < 0 {
		sizeMB = -1
	}

	qualityText := "Original Quality"
	if contentType != "" {
		qualityText = fmt.Sprintf("Direct Link (%s)", contentType)
	}

	return &VideoInfo{
		Title:       filename,
		IsVideoSite: false,
		Options: []VideoQualityOption{
			{
				FormatID:    "",
				Quality:     qualityText,
				SizeMB:      sizeMB,
				Extension:   ext,
				Resolution:  "Original",
				IsAudioOnly: false,
			},
		},
	}, nil
}

func parseYtDlpFormats(formats []YtDlpFormat) []VideoQualityOption {
	var bestAudio *YtDlpFormat
	for i := range formats {
		f := &formats[i]
		if f.Vcodec == "none" && f.Acodec != "none" {
			if bestAudio == nil {
				bestAudio = f
			} else {
				if f.Size() >= bestAudio.Size() {
					bestAudio = f
				}
			}
		}
	}

	type VideoGroup struct {
		BestFormat YtDlpFormat
		Quality    string
		Height     int
		FPS        int
	}

	groups := make(map[string]*VideoGroup)
	for _, f := range formats {
		if f.Vcodec == "none" {
			continue
		}
		if f.Height == 0 {
			continue
		}
		if f.Ext == "mhtml" || strings.Contains(f.FormatNote, "storyboard") {
			continue
		}

		var qStr string
		if f.FPS > 30 {
			qStr = fmt.Sprintf("%dp (%dfps)", f.Height, f.FPS)
		} else {
			qStr = fmt.Sprintf("%dp", f.Height)
		}

		groups[qStr] = &VideoGroup{
			BestFormat: f,
			Quality:    qStr,
			Height:     f.Height,
			FPS:        f.FPS,
		}
	}

	var sortedGroups []*VideoGroup
	for _, g := range groups {
		sortedGroups = append(sortedGroups, g)
	}

	sort.Slice(sortedGroups, func(i, j int) bool {
		if sortedGroups[i].Height != sortedGroups[j].Height {
			return sortedGroups[i].Height > sortedGroups[j].Height
		}
		return sortedGroups[i].FPS > sortedGroups[j].FPS
	})

	var options []VideoQualityOption
	for _, g := range sortedGroups {
		var formatID string
		var sizeBytes int64
		var ext string

		if g.BestFormat.Acodec == "none" {
			// Video only, needs to be merged with best audio
			if bestAudio != nil {
				formatID = fmt.Sprintf("%s+%s", g.BestFormat.FormatID, bestAudio.FormatID)
				vSize := g.BestFormat.Size()
				aSize := bestAudio.Size()
				if vSize > 0 && aSize > 0 {
					sizeBytes = vSize + aSize
				} else if vSize > 0 {
					sizeBytes = vSize
				}
			} else {
				formatID = g.BestFormat.FormatID
				sizeBytes = g.BestFormat.Size()
			}
			ext = "mp4" // Merged files are output as mp4
		} else {
			// Combined format
			formatID = g.BestFormat.FormatID
			sizeBytes = g.BestFormat.Size()
			ext = g.BestFormat.Ext
		}

		sizeMB := float64(sizeBytes) / (1024 * 1024)
		if sizeBytes <= 0 {
			sizeMB = -1
		}

		options = append(options, VideoQualityOption{
			FormatID:    formatID,
			Quality:     g.Quality,
			SizeMB:      sizeMB,
			Extension:   ext,
			Resolution:  fmt.Sprintf("%dx%d", g.BestFormat.Width, g.BestFormat.Height),
			FPS:         g.BestFormat.FPS,
			IsAudioOnly: false,
		})
	}

	// Add Audio Only Option
	if bestAudio != nil {
		sizeBytes := bestAudio.Size()
		sizeMB := float64(sizeBytes) / (1024 * 1024)
		if sizeBytes <= 0 {
			sizeMB = -1
		}
		options = append(options, VideoQualityOption{
			FormatID:    bestAudio.FormatID,
			Quality:     fmt.Sprintf("Audio Only (Best, %s)", bestAudio.Ext),
			SizeMB:      sizeMB,
			Extension:   bestAudio.Ext,
			Resolution:  "audio",
			FPS:         0,
			IsAudioOnly: true,
		})
	}

	return options
}

func filenameFromURL(url string) string {
	base := filepath.Base(url)
	for i, c := range base {
		if c == '?' || c == '#' {
			base = base[:i]
			break
		}
	}
	if base == "" || base == "." || base == "/" {
		return "download"
	}
	return base
}
