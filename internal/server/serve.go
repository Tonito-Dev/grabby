package server

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"

	"github.com/Tonito-Dev/grabby/internal/queue"
	"github.com/gorilla/websocket"
)

// DownloadRequest is the JSON payload sent by the browser extension.
type DownloadRequest struct {
	URL      string            `json:"url"`
	Filename string            `json:"filename"`
	Headers  map[string]string `json:"headers"`
	Cookies  string            `json:"cookies"`
}

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool {
		// Allow connections from browser extensions on localhost
		return true
	},
}

// Start launches the WebSocket server on addr (e.g. ":9614").
func Start(addr string, q *queue.Queue) error {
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

			// Merge cookies into headers
			if req.Cookies != "" {
				if req.Headers == nil {
					req.Headers = make(map[string]string)
				}
				req.Headers["Cookie"] = req.Cookies
			}

			id := q.Add(req.URL, req.Filename, req.Headers)
			log.Printf("Queued download [%s]: %s", id[:8], req.URL)

			// Acknowledge back to extension
			ack, _ := json.Marshal(map[string]string{"status": "queued", "id": id})
			conn.WriteMessage(websocket.TextMessage, ack)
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
