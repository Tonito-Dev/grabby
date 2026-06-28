package main

import (
	"embed"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"runtime"

	"github.com/Tonito-Dev/grabby/internal/history"
	"github.com/Tonito-Dev/grabby/internal/queue"
	"github.com/Tonito-Dev/grabby/internal/server"
	"github.com/wailsapp/wails/v2"
	"github.com/wailsapp/wails/v2/pkg/options"
	"github.com/wailsapp/wails/v2/pkg/options/assetserver"
	_ "modernc.org/sqlite"
)

//go:embed all:frontend/dist
var assets embed.FS

func setupAutostart() {
	if runtime.GOOS != "linux" {
		return
	}

	execPath, err := os.Executable()
	if err != nil {
		log.Printf("Failed to get executable path: %v", err)
		return
	}

	homeDir, err := os.UserHomeDir()
	if err != nil {
		log.Printf("Failed to get home directory: %v", err)
		return
	}

	autostartDir := filepath.Join(homeDir, ".config", "autostart")
	if err := os.MkdirAll(autostartDir, 0755); err != nil {
		log.Printf("Failed to create autostart directory: %v", err)
		return
	}

	desktopFileContent := fmt.Sprintf(`[Desktop Entry]
Type=Application
Exec=%s --hidden
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
Name=grabby
Comment=Start grabby in background on startup
Icon=grabby
Categories=Network;FileTransfer;
`, execPath)

	desktopFilePath := filepath.Join(autostartDir, "grabby.desktop")
	if err := os.WriteFile(desktopFilePath, []byte(desktopFileContent), 0644); err != nil {
		log.Printf("Failed to write autostart desktop file: %v", err)
	} else {
		log.Printf("Configured autostart: %s", desktopFilePath)
	}
}

func main() {
	// Parse CLI arguments to see if we should start hidden
	startHidden := false
	for _, arg := range os.Args[1:] {
		if arg == "--hidden" || arg == "--background" {
			startHidden = true
			break
		}
	}

	// Register app to start on system boot (only on Linux)
	setupAutostart()

	// Download output directory
	homeDir, err := os.UserHomeDir()
	if err != nil {
		log.Fatal(err)
	}

	outputDir := homeDir + "/Downloads"
	if err := os.MkdirAll(outputDir, 0o755); err != nil {
		log.Fatal(err)
	}

	// Open history database
	historyPath := filepath.Join(homeDir, ".local", "share", "grabby", "history.db")
	if err := os.MkdirAll(filepath.Dir(historyPath), 0o755); err != nil {
		log.Fatal(err)
	}
	hist, err := history.New(historyPath)
	if err != nil {
		log.Fatal(err)
	}
	defer hist.Close()

	// Creating download queue
	q := queue.New(outputDir, hist)

	// Create app instance (events will be wired in startup)
	app := NewApp(q, outputDir)

	// Start WebSocket server in background
	go func() {
		fmt.Println("Starting WebSocket server on ws://localhost:9614/ws ...")
		if err := server.Start(":9614", q, func() {
			log.Println("Download triggered by extension, bringing app window to front...")
			app.Show()
		}); err != nil {
			log.Printf("Server error: %v", err)
		}
	}()

	// Create application with options
	err = wails.Run(&options.App{
		Title:             "grabby",
		Width:             1024,
		Height:            768,
		StartHidden:       startHidden,
		HideWindowOnClose: true,
		SingleInstanceLock: &options.SingleInstanceLock{
			UniqueId: "grabby-download-manager-lock-uuid",
			OnSecondInstanceLaunch: func(secondInstanceData options.SecondInstanceData) {
				log.Println("Second instance launched, bringing existing window to front...")
				app.Show()
			},
		},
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
