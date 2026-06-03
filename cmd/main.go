package main

import (
	"fmt"
	"log"
	"os"

	"github.com/Tonito-Dev/grabby/internal/queue"
	"github.com/Tonito-Dev/grabby/internal/server"
	"github.com/Tonito-Dev/grabby/internal/tui"
	tea "github.com/charmbracelet/bubbletea"
)

func main() {
	// Download output directory
	homeDir, err := os.UserHomeDir()
	if err != nil {
		log.Fatal(err)
	}

	outputDir := homeDir + "/Downloads"
	if err := os.MkdirAll(outputDir, 0o755); err != nil {
		log.Fatal(err)
	}

	// Creating download queue
	q := queue.New(outputDir)

	// Channel to push events into Bubble Tea
	eventCh := make(chan tea.Msg, 64)

	// wiring queue events -> Bubble Tea Channel
	q.OnEvent = func(msg tea.Msg) {
		eventCh <- msg
	}

	// starting webSocket server in Background
	go func() {
		fmt.Println("Starting webSocket server on ws://localhost:9614/ws ...")
		if err := server.Start(":9614", q); err != nil {
			log.Printf("Server error: %v", err)
		}
	}()

	// start Bubble Tea TUI
	model := tui.NewModel(q, eventCh)
	p := tea.NewProgram(model, tea.WithAltScreen())

	// Forward events from channel into Bubble Tea program
	go func() {
		for msg := range eventCh {
			p.Send(msg)
		}
	}()

	if _, err := p.Run(); err != nil {
		log.Fatal(err)
	}
}
