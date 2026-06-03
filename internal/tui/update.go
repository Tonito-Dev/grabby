package tui

import (
	"github.com/Tonito-Dev/grabby/internal/queue"
	tea "github.com/charmbracelet/bubbletea"
)

func (m Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch m.view {
	case ViewAddURL:
		return m.updateAddURL(msg)
	case ViewHelp:
		return m.updateHelp(msg)
	default:
		return m.updateList(msg)
	}
}

// ── List view ────────────────────────────────────────────────────────────────

func (m Model) updateList(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {

	case tea.WindowSizeMsg:
		m.width = msg.Width
		m.height = msg.Height

	case tea.KeyMsg:
		switch msg.String() {
		case "q", "ctrl+c":
			return m, tea.Quit

		case "?":
			m.view = ViewHelp

		case "a":
			m.view = ViewAddURL
			m.urlInput.SetValue("")
			m.inputErr = ""
			return m, m.urlInput.Focus()

		case "j", "down":
			m.selected++
			m.clampSelected()

		case "k", "up":
			m.selected--
			m.clampSelected()

		case "p":
			if id := m.selectedID(); id != "" {
				m.q.Pause(id)
			}

		case "r":
			if id := m.selectedID(); id != "" {
				m.q.Resume(id)
			}

		case "c", "x":
			if id := m.selectedID(); id != "" {
				m.q.Cancel(id)
			}
		}

	// Events pushed from download goroutines
	case queue.AddedMsg:
		m.addOrUpdateRow(msg.Item)
		m.clampSelected()

	case queue.ProgressMsg:
		if idx, ok := m.rowIndex[msg.ID]; ok {
			r := &m.rows[idx]
			r.Received = msg.Received
			if msg.Total > 0 {
				r.Total = msg.Total
			}
			r.Speed = msg.Speed
			r.Status = msg.Status
		}
	}

	return m, nil
}

// ── Add-URL view ─────────────────────────────────────────────────────────────

func (m Model) updateAddURL(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.KeyMsg:
		switch msg.String() {
		case "esc":
			m.view = ViewList
			return m, nil

		case "enter":
			url := m.urlInput.Value()
			if url == "" {
				m.inputErr = "URL cannot be empty"
				return m, nil
			}
			m.q.Add(url, "", nil)
			m.view = ViewList
			m.inputErr = ""
			return m, nil
		}
	}

	var cmd tea.Cmd
	m.urlInput, cmd = m.urlInput.Update(msg)
	return m, cmd
}

// ── Help view ─────────────────────────────────────────────────────────────────

func (m Model) updateHelp(msg tea.Msg) (tea.Model, tea.Cmd) {
	if _, ok := msg.(tea.KeyMsg); ok {
		m.view = ViewList
	}
	return m, nil
}
