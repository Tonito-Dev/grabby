package server

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"sync"
	"time"

	"github.com/Tonito-Dev/grabby/internal/queue"
	"github.com/gorilla/websocket"
)

// DownloadRequest is the JSON payload sent by the browser extension.
type DownloadRequest struct {
	URL        string            `json:"url"`
	Filename   string            `json:"filename"`
	Headers    map[string]string `json:"headers"`
	Cookies    string            `json:"cookies"`
	Referer    string            `json:"referer"`
	DownloadID int               `json:"downloadId,omitempty"`
}

// hub keeps track of every connected extension so we can broadcast
// terminal-state events back to them (used to delete the junk file that
// chrome.downloads.onDeterminingFilename wrote).
type hub struct {
	mu    sync.Mutex
	conns map[*websocket.Conn]struct{}
}

func newHub() *hub {
	return &hub{conns: make(map[*websocket.Conn]struct{})}
}

func (h *hub) add(c *websocket.Conn) {
	h.mu.Lock()
	h.conns[c] = struct{}{}
	h.mu.Unlock()
}

func (h *hub) remove(c *websocket.Conn) {
	h.mu.Lock()
	delete(h.conns, c)
	h.mu.Unlock()
}

func (h *hub) broadcast(payload any) {
	data, err := json.Marshal(payload)
	if err != nil {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	for c := range h.conns {
		if err := c.WriteMessage(websocket.TextMessage, data); err != nil {
			log.Printf("broadcast write error, dropping connection: %v", err)
			delete(h.conns, c)
		}
	}
}

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool {
		// Allow connections from browser extensions on localhost
		return true
	},
}

// Start launches the WebSocket server on addr (e.g. ":9614").
func Start(addr string, q *queue.Queue) error {
	h := newHub()

	// When any download reaches a terminal state, tell every connected
	// extension so it can drop the corresponding junk file.
	q.OnComplete = func(itemID string, browserDownloadID int) {
		if browserDownloadID == 0 {
			return
		}
		h.broadcast(map[string]any{
			"type":       "complete",
			"id":         itemID,
			"downloadId": browserDownloadID,
		})
	}

	mux := http.NewServeMux()

	// WebSocket endpoint for browser extension
	mux.HandleFunc("/ws", func(w http.ResponseWriter, r *http.Request) {
		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			log.Printf("WebSocket upgrade error: %v", err)
			return
		}
		defer conn.Close()
		log.Printf("Browser extension connected from %s", r.RemoteAddr)

		h.add(conn)
		defer h.remove(conn)

		conn.SetReadDeadline(time.Now().Add(60 * time.Second))
		conn.SetPongHandler(func(string) error {
			conn.SetReadDeadline(time.Now().Add(60 * time.Second))
			return nil
		})

		go func() {
			ticker := time.NewTicker(30 * time.Second)
			defer ticker.Stop()
			for range ticker.C {
				if err := conn.WriteControl(websocket.PingMessage, nil, time.Now().Add(10*time.Second)); err != nil {
					return
				}
			}
		}()

		for {
			_, msg, err := conn.ReadMessage()
			if err != nil {
				if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway) {
					log.Printf("WebSocket closed: %v", err)
				}
				break
			}

			var req DownloadRequest
			if err := json.Unmarshal(msg, &req); err != nil {
				log.Printf("Invalid download request: %v", err)
				continue
			}

			if req.URL == "" {
				continue
			}

			// Merge cookies + referer into headers
			if req.Cookies != "" || req.Referer != "" {
				if req.Headers == nil {
					req.Headers = make(map[string]string)
				}
				if req.Cookies != "" {
					req.Headers["Cookie"] = req.Cookies
				}
				if req.Referer != "" {
					req.Headers["Referer"] = req.Referer
				}
			}

			var id string
			if req.DownloadID > 0 {
				if existingID := q.FindByBrowserDownloadID(req.DownloadID); existingID != "" {
					log.Printf("Duplicate download [%s] skipped (already queued)", existingID[:8])
					id = existingID
				} else {
					id = q.AddWithBrowser(req.URL, req.Filename, req.Headers, req.DownloadID)
				}
			} else {
				id = q.Add(req.URL, req.Filename, req.Headers)
			}
			log.Printf("Queued download [%s]: %s", id[:8], req.URL)

			ack, _ := json.Marshal(map[string]string{"status": "queued", "id": id})
			if err := conn.WriteMessage(websocket.TextMessage, ack); err != nil {
				break
			}
		}
	})

	// Health check endpoint
	mux.HandleFunc("/ping", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		fmt.Fprintln(w, `{"status":"ok","app":"grabby"}`)
	})

	log.Printf("grabby server listening on %s", addr)
	return http.ListenAndServe(addr, mux)
}
