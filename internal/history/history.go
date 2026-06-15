package history

import (
	"database/sql"
	"fmt"
	"time"
)

type HistoryItem struct {
	ID          string `json:"id"`
	URL         string `json:"url"`
	Filename    string `json:"filename"`
	Status      string `json:"status"`
	TotalBytes  int64  `json:"totalBytes"`
	Error       string `json:"error,omitempty"`
	AddedAt     int64  `json:"addedAt"`
	CompletedAt int64  `json:"completedAt"`
}

type History struct {
	db *sql.DB
}

func New(dbPath string) (*History, error) {
	db, err := sql.Open("sqlite", dbPath)
	if err != nil {
		return nil, fmt.Errorf("open history db: %w", err)
	}

	if _, err := db.Exec("PRAGMA journal_mode=WAL"); err != nil {
		db.Close()
		return nil, fmt.Errorf("set pragma: %w", err)
	}

	schema := `
	CREATE TABLE IF NOT EXISTS history (
		id           TEXT PRIMARY KEY,
		url          TEXT NOT NULL,
		filename     TEXT NOT NULL,
		status       TEXT NOT NULL,
		total_bytes  INTEGER NOT NULL DEFAULT 0,
		error        TEXT NOT NULL DEFAULT '',
		added_at     INTEGER NOT NULL,
		completed_at INTEGER NOT NULL
	);`
	if _, err := db.Exec(schema); err != nil {
		db.Close()
		return nil, fmt.Errorf("create schema: %w", err)
	}

	return &History{db: db}, nil
}

func (h *History) Save(item *HistoryItem) error {
	_, err := h.db.Exec(
		`INSERT OR REPLACE INTO history (id, url, filename, status, total_bytes, error, added_at, completed_at)
		 VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
		item.ID, item.URL, item.Filename, item.Status, item.TotalBytes, item.Error, item.AddedAt, item.CompletedAt,
	)
	return err
}

func (h *History) GetAll() ([]HistoryItem, error) {
	rows, err := h.db.Query(`SELECT id, url, filename, status, total_bytes, error, added_at, completed_at FROM history ORDER BY completed_at DESC`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var items []HistoryItem
	for rows.Next() {
		var item HistoryItem
		if err := rows.Scan(&item.ID, &item.URL, &item.Filename, &item.Status, &item.TotalBytes, &item.Error, &item.AddedAt, &item.CompletedAt); err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (h *History) Remove(id string) error {
	_, err := h.db.Exec(`DELETE FROM history WHERE id = ?`, id)
	return err
}

func (h *History) Clear() error {
	_, err := h.db.Exec(`DELETE FROM history`)
	return err
}

func (h *History) Close() error {
	return h.db.Close()
}

func NowMillis() int64 {
	return time.Now().UnixMilli()
}
