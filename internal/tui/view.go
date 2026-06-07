package tui

import (
	"fmt"
	"strings"

	"github.com/Tonito-Dev/grabby/internal/downloader"
	"github.com/charmbracelet/lipgloss"
)

// ── Styles ────────────────────────────────────────────────────────────────────

var (
	titleStyle = lipgloss.NewStyle().
			Bold(true).
			Foreground(colorPurple).
			PaddingLeft(2)

	headerStyle = lipgloss.NewStyle().
			Foreground(lipgloss.Color("#f5f0f0")).
			PaddingLeft(2)

	selectedRowStyle = lipgloss.NewStyle().
				Background(lipgloss.Color("#1a1040")).
				Bold(true)

	filenameStyle = lipgloss.NewStyle().
			Foreground(lipgloss.Color("#f0f0f0"))

	speedStyle = lipgloss.NewStyle().
			Foreground(colorGreen)

	dimStyle = lipgloss.NewStyle().
			Foreground(lipgloss.Color("#f5f0f0"))

	errorStyle = lipgloss.NewStyle().
			Foreground(colorRed)

	pausedStyle = lipgloss.NewStyle().
			Foreground(colorYellow)

	completeStyle = lipgloss.NewStyle().
			Foreground(colorGreen)

	keyStyle = lipgloss.NewStyle().
			Foreground(colorPurple).
			Bold(true)

	inputBoxStyle = lipgloss.NewStyle().
			Border(lipgloss.RoundedBorder()).
			BorderForeground(colorPurple).
			Padding(1, 2).
			Width(68)

	errMsgStyle = lipgloss.NewStyle().
			Foreground(colorRed).
			PaddingLeft(2)
)

// ── View dispatcher ───────────────────────────────────────────────────────────

func (m Model) View() string {
	switch m.view {
	case ViewAddURL:
		return m.viewAddURL()
	case ViewHelp:
		return m.viewHelp()
	default:
		return m.viewList()
	}
}

// ── List view ─────────────────────────────────────────────────────────────────

func (m Model) viewList() string {
	var sb strings.Builder

	// Title bar
	sb.WriteString(titleStyle.Render("⬇  grabby — Go Download Manager"))
	sb.WriteString("\n")
	sb.WriteString(headerStyle.Render(
		fmt.Sprintf("  %d download(s)   output: ~/Downloads", len(m.rows)),
	))
	sb.WriteString("\n\n")

	if len(m.rows) == 0 {
		sb.WriteString(dimStyle.Render("  No downloads yet. "))
		sb.WriteString(dimStyle.Render("  Press [a] to add a URL, or install the browser extension.\n"))
	}

	for i, row := range m.rows {
		line := m.renderRow(row)
		if i == m.selected {
			// Pad line to full width for highlight
			padded := padRight(line, m.width)
			sb.WriteString(selectedRowStyle.Render(padded))
		} else {
			sb.WriteString(line)
		}
		sb.WriteString("\n")
	}

	// Status bar / keybindings
	sb.WriteString("\n")
	sb.WriteString(m.renderStatusBar())

	return sb.String()
}

func (m Model) renderRow(row DownloadRow) string {
	// Filename (truncated)
	name := truncate(row.Filename, 38)
	nameStr := filenameStyle.Render(fmt.Sprintf("  %-38s", name))

	// Progress bar + percent
	barStr := ""
	pctStr := ""
	if row.Total > 0 {
		pct := float64(row.Received) / float64(row.Total)
		if pct > 1 {
			pct = 1
		}
		barStr = row.Bar.ViewAs(pct)
		pctStr = fmt.Sprintf("%5.1f%%", pct*100)
	} else {
		barStr = row.Bar.ViewAs(0)
		pctStr = "  ?  "
	}

	// Speed
	speedStr := speedStyle.Render(fmt.Sprintf("%8s", formatSpeed(row.Speed)))

	// Size
	sizeStr := dimStyle.Render(fmt.Sprintf("%s / %s",
		formatBytes(row.Received), formatBytes(row.Total)))

	// Status badge
	statusStr := renderStatus(row.Status)

	return fmt.Sprintf("%s  %s %s  %s  %s  %s",
		nameStr, barStr, pctStr, speedStr, sizeStr, statusStr)
}

func renderStatus(s downloader.Status) string {
	switch s {
	case downloader.StatusDownloading:
		return speedStyle.Render("↓ Downloading")
	case downloader.StatusPaused:
		return pausedStyle.Render("⏸ Paused")
	case downloader.StatusComplete:
		return completeStyle.Render("✓ Complete")
	case downloader.StatusFailed:
		return errorStyle.Render("✗ Failed")
	case downloader.StatusMerging:
		return pausedStyle.Render("⚙ Merging")
	default:
		return dimStyle.Render("· Pending")
	}
}

func (m Model) renderStatusBar() string {
	keys := []struct{ key, desc string }{
		{"a", "add URL"},
		{"j/k", "navigate"},
		{"p", "pause"},
		{"r", "resume"},
		{"c", "cancel"},
		{"?", "help"},
		{"q", "quit"},
	}

	var parts []string
	for _, k := range keys {
		parts = append(parts, keyStyle.Render(k.key)+" "+dimStyle.Render(k.desc))
	}
	return "  " + strings.Join(parts, dimStyle.Render("  │  ")) + "\n"
}

// ── Add URL view ──────────────────────────────────────────────────────────────

func (m Model) viewAddURL() string {
	var sb strings.Builder

	sb.WriteString(titleStyle.Render("⬇  grabby — Add Download"))
	sb.WriteString("\n\n")

	content := "Paste a URL to download:\n\n" + m.urlInput.View()
	sb.WriteString(inputBoxStyle.Render(content))
	sb.WriteString("\n\n")

	if m.inputErr != "" {
		sb.WriteString(errMsgStyle.Render("  ✗ " + m.inputErr))
		sb.WriteString("\n\n")
	}

	sb.WriteString(dimStyle.Render("  [enter] start download   [esc] cancel"))
	return sb.String()
}

// ── Help view ─────────────────────────────────────────────────────────────────

func (m Model) viewHelp() string {
	helpStyle := lipgloss.NewStyle().
		Border(lipgloss.RoundedBorder()).
		BorderForeground(colorPurple).
		Padding(1, 3).
		Width(50)

	content := lipgloss.JoinVertical(
		lipgloss.Left,
		titleStyle.Render("grabby — Keyboard Shortcuts"),
		"",
		keyRow("a", "Add a URL manually"),
		keyRow("j / ↓", "Move selection down"),
		keyRow("k / ↑", "Move selection up"),
		keyRow("p", "Pause selected download"),
		keyRow("r", "Resume paused download"),
		keyRow("c / x", "Cancel selected download"),
		keyRow("?", "Toggle this help"),
		keyRow("q / ctrl+c", "Quit"),
		"",
		dimStyle.Render("Browser extension sends downloads"),
		dimStyle.Render("automatically to ws://localhost:9614/ws"),
		"",
		dimStyle.Render("Press any key to go back..."),
	)

	return "\n\n  " + helpStyle.Render(content)
}

func keyRow(key, desc string) string {
	return fmt.Sprintf(
		"  %s  %s",
		keyStyle.Render(fmt.Sprintf("%-14s", key)),
		dimStyle.Render(desc),
	)
}

// ── Helpers ───────────────────────────────────────────────────────────────────

func truncate(s string, max int) string {
	if len(s) <= max {
		return s
	}
	return s[:max-3] + "..."
}

func padRight(s string, width int) string {
	// Strip ANSI for length calculation is complex; just append spaces
	if len(s) < width {
		return s + strings.Repeat(" ", width-len(s))
	}
	return s
}

func formatBytes(b int64) string {
	if b <= 0 {
		return "?"
	}
	const unit = 1024
	if b < unit {
		return fmt.Sprintf("%d B", b)
	}
	div, exp := int64(unit), 0
	for n := b / unit; n >= unit; n /= unit {
		div *= unit
		exp++
	}
	return fmt.Sprintf("%.1f %cB", float64(b)/float64(div), "KMGTPE"[exp])
}

func formatSpeed(bps float64) string {
	if bps <= 0 {
		return "--"
	}
	return formatBytes(int64(bps)) + "/s"
}
