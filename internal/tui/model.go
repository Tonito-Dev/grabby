package tui

import (
	"sort"
	"time"

	"github.com/Tonito-Dev/grabby/internal/downloader"
	"github.com/Tonito-Dev/grabby/internal/queue"
	"github.com/charmbracelet/bubbles/progress"
	"github.com/charmbracelet/bubbles/textinput"
	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

// ViewState controls what the TUI is showing.
type ViewState int

const (
	ViewList ViewState = iota
	ViewAddURL
	ViewHelp
)

// DownloadRow is the TUI representation of one download.
type DownloadRow struct {
	ID       string
	Filename string
	Received int64
	Total    int64
	Speed    float64
	Status   downloader.Status
	Bar      progress.Model
	AddedAt  time.Time
}

// Model is the root Bubble Tea model.
type Model struct {
	rows     []DownloadRow  // ordered list for display
	rowIndex map[string]int // id -> index in rows
	selected int
	view     ViewState
	width    int
	height   int

	urlInput textinput.Model
	inputErr string

	q       *queue.Queue
	eventCh <-chan tea.Msg
}

// NewModel creates the initial TUI model.
func NewModel(q *queue.Queue, eventCh <-chan tea.Msg) Model {
	ti := textinput.New()
	ti.Placeholder = "https://..."
	ti.Width = 60
	ti.CharLimit = 2048

	return Model{
		rows:     []DownloadRow{},
		rowIndex: make(map[string]int),
		q:        q,
		eventCh:  eventCh,
		urlInput: ti,
	}
}

func (m Model) Init() tea.Cmd {
	return nil
}

// newProgressBar returns a styled progress bar.
func newProgressBar() progress.Model {
	return progress.New(
		progress.WithGradient("#7B61FF", "#00ff88"),
		progress.WithoutPercentage(),
		progress.WithWidth(36),
	)
}

// addOrUpdateRow inserts or refreshes a DownloadRow.
func (m *Model) addOrUpdateRow(item queue.Item) {
	if idx, ok := m.rowIndex[item.ID]; ok {
		r := &m.rows[idx]
		r.Received = item.Received
		r.Total = item.Total
		r.Speed = item.Speed
		r.Status = item.Status
		return
	}

	row := DownloadRow{
		ID:       item.ID,
		Filename: item.Filename,
		Received: item.Received,
		Total:    item.Total,
		Speed:    item.Speed,
		Status:   item.Status,
		Bar:      newProgressBar(),
		AddedAt:  item.AddedAt,
	}
	m.rows = append(m.rows, row)
	// Keep sorted by time added
	sort.Slice(m.rows, func(i, j int) bool {
		return m.rows[i].AddedAt.Before(m.rows[j].AddedAt)
	})
	// Rebuild index
	m.rowIndex = make(map[string]int, len(m.rows))
	for i, r := range m.rows {
		m.rowIndex[r.ID] = i
	}
}

// selectedID returns the ID of the currently selected row, or "".
func (m *Model) selectedID() string {
	if len(m.rows) == 0 || m.selected >= len(m.rows) {
		return ""
	}
	return m.rows[m.selected].ID
}

// clampSelected keeps the cursor in bounds.
func (m *Model) clampSelected() {
	if m.selected < 0 {
		m.selected = 0
	}
	if len(m.rows) > 0 && m.selected >= len(m.rows) {
		m.selected = len(m.rows) - 1
	}
}

// Palette
var (
	colorPurple = lipgloss.Color("#7B61FF")
	colorGreen  = lipgloss.Color("#00ff88")
	colorDim    = lipgloss.Color("#555555")
	colorRed    = lipgloss.Color("#ff4466")
	colorYellow = lipgloss.Color("#ffcc00")
)
