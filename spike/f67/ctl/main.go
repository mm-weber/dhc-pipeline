package main

import (
	"fmt"
	"net/http"
	"os"
	"strings"
)

func main() {
	if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], "serve") {
		http.ListenAndServe(":0", http.FileServer(http.Dir(".")))
	}
	fmt.Println("ctl")
}
