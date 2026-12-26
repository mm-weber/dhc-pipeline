#!/bin/bash
B=/home/node/.cache/dhc-image-scan/build; export GOTOOLCHAIN=go1.27.5 GOPROXY='https://proxy.golang.org|direct' GOTMPDIR=$B/tmp CGO_ENABLED=0 GOFLAGS=-mod=mod
cd $B/coredns || exit 1
go mod download 2>&1 | cut -c1-200 | tail -3
L="-s -w -X github.com/coredns/coredns/coremain.GitCommit=a6fde3f"
go build -p 4 -trimpath -ldflags "$L" -o $B/bin/cdns-go/coredns . && echo built-go
go get golang.org/x/net@v0.65.0 golang.org/x/crypto@v0.62.0 2>&1 | tail -3
go build -p 4 -trimpath -ldflags "$L" -o $B/bin/cdns-all/coredns . && echo built-all
