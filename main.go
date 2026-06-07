package main

import (
	"embed"
	"fmt"
	"log"
	"os"

	"github.com/Tonito-Dev/grabby/internal/queue"
	"github.com/Tonito-Dev/grabby/internal/server"
	"github.com/wailsapp/wails/v2"
	"github.com/wailsapp/wails/v2/pkg/options"
	"github.com/wailsapp/wails/v2/pkg/options/assetserver"
)

//go:embed all:frontend/dist
var assets embed.FS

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

	// Create app instance (events will be wired in startup)
	app := NewApp(q, outputDir)

	// Start WebSocket server in background
	go func() {
		fmt.Println("Starting WebSocket server on ws://localhost:9614/ws ...")
		if err := server.Start(":9614", q); err != nil {
			log.Printf("Server error: %v", err)
		}
	}()

	// Create application with options
	err = wails.Run(&options.App{
		Title:  "grabby",
		Width:  1024,
		Height: 768,
		AssetServer: &assetserver.Options{
			Assets: assets,
		},
		BackgroundColour: &options.RGBA{R: 18, G: 18, B: 24, A: 1},
		OnStartup:        app.startup,
		OnShutdown:       app.shutdown,
		Bind: []interface{}{
			app,
		},
	})

	if err != nil {
		println("Error:", err.Error())
	}
}
