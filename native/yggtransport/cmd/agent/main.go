package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	ygg "gestorufu.local/yggtransport"
	"os"
)

// The desktop owns this child process and sends secrets through stdin only.
// No configuration file, secret command-line argument or admin socket exists.
func main() {
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 4096), 1024*1024)
	if !scanner.Scan() {
		return
	}
	var args struct {
		Identity  string
		Peers     []string
		LocalPort int
	}
	if json.Unmarshal(scanner.Bytes(), &args) != nil {
		os.Exit(2)
	}
	if args.Identity == "" {
		identity, err := ygg.GenerateIdentity()
		if err != nil {
			os.Exit(3)
		}
		json.NewEncoder(os.Stdout).Encode(map[string]string{"identity": identity})
		// Wait for the owner to protect the identity before starting the node.
		if !scanner.Scan() || string(scanner.Bytes()) != "persisted" {
			return
		}
		args.Identity = identity
	}
	peers, _ := json.Marshal(args.Peers)
	node, err := ygg.NewNode(args.Identity, string(peers))
	if err != nil {
		fmt.Fprintln(os.Stderr, "transport initialization failed")
		os.Exit(4)
	}
	defer node.Stop()
	if err = node.StartGateway(args.LocalPort); err != nil {
		os.Exit(5)
	}
	json.NewEncoder(os.Stdout).Encode(map[string]string{"address": node.Address()})
	// stdin closure is the parent's lifetime boundary, including crash/rollback.
	for scanner.Scan() {
		if scanner.Text() == "stop" {
			return
		}
	}
}
