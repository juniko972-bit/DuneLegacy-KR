package main

import (
  "fmt"
  "io"
  "log"
  "net"
  "net/http"
  "os"
  "path/filepath"
  "strings"
  "time"
)

const port = "8765"

var allowed = map[string]string{
  "/": "index.html",
  "/index.html": "index.html",
  "/dunelegacy.js": "dunelegacy.js",
  "/dunelegacy.wasm": "dunelegacy.wasm",
  "/fflate.js": "fflate.js",
  "/launcher.js": "launcher.js",
  "/COPYING.txt": "COPYING.txt",
}

func main() {
  exe, err := os.Executable()
  if err != nil { log.Fatal(err) }
  folder := filepath.Join(filepath.Dir(exe), "web")
  for _, name := range allowed {
    if stat, err := os.Stat(filepath.Join(folder, name)); err != nil || !stat.Mode().IsRegular() {
      log.Fatalf("Missing web/%s. Extract the entire ZIP before launching.", name)
    }
  }
  handler := http.HandlerFunc(func(w http.ResponseWriter,r *http.Request) {
    if r.Method != http.MethodGet && r.Method != http.MethodHead {
      w.Header().Set("Allow","GET, HEAD")
      http.Error(w,"Method not allowed",http.StatusMethodNotAllowed); return
    }
    name, ok := allowed[r.URL.Path]
    if !ok { http.NotFound(w,r); return }
    f,err:=os.Open(filepath.Join(folder,name))
    if err!=nil { http.NotFound(w,r); return }
    defer f.Close()
    st,err:=f.Stat(); if err!=nil || !st.Mode().IsRegular() {http.NotFound(w,r); return}
    switch filepath.Ext(name) {
    case ".wasm": w.Header().Set("Content-Type","application/wasm")
    case ".js": w.Header().Set("Content-Type","text/javascript; charset=utf-8")
    case ".html": w.Header().Set("Content-Type","text/html; charset=utf-8")
    case ".txt": w.Header().Set("Content-Type","text/plain; charset=utf-8")
    }
    w.Header().Set("Cache-Control","no-store")
    w.Header().Set("X-Content-Type-Options","nosniff")
    w.Header().Set("Referrer-Policy","no-referrer")
    http.ServeContent(w,r,name,st.ModTime(),f)
  })
  fmt.Println("Dune Legacy KR - private LAN test v0.1")
  fmt.Println("Keep this window open. Press Ctrl+C to stop.")
  fmt.Println("On this PC: http://127.0.0.1:"+port)
  var listeners []net.Listener
  addresses:=[]string{"127.0.0.1"}
  seen:=map[string]bool{"127.0.0.1":true}
  ifaces,_:=net.Interfaces()
  for _,iface:= range ifaces {
    if iface.Flags&net.FlagUp==0 || iface.Flags&net.FlagLoopback!=0 {continue}
    addrs,_:=iface.Addrs()
    for _,addr:=range addrs {
      ip,_,err:=net.ParseCIDR(addr.String());if err!=nil {continue}
      if ip.To4()==nil || !ip.IsPrivate() || seen[ip.String()] {continue}
      seen[ip.String()]=true;addresses=append(addresses,ip.String())
    }
  }
  for _,a:=range addresses {
    ln,err:=net.Listen("tcp4",net.JoinHostPort(a,port))
    if err!=nil {fmt.Printf("Could not listen on %s: %v\n",a,err);continue}
    listeners=append(listeners,ln)
    if a!="127.0.0.1" {fmt.Println("On iPhone (same Wi-Fi): http://"+a+":"+port)}
  }
  if len(listeners)==0 {log.Fatal("No available listener. Check port 8765.")}
  if len(addresses)==1 {fmt.Println("No private LAN IPv4 found. Connect this PC to Wi-Fi or LAN.")}
  fmt.Println("Only the engine's six static files are served. No ZIP upload endpoint.")
  errs:=make(chan error,len(listeners))
  for _,ln:=range listeners {
    srv:=&http.Server{Handler: handler,ReadHeaderTimeout:5*time.Second,IdleTimeout:30*time.Second,
      ErrorLog:log.New(io.Discard,"",0)}
    go func(l net.Listener){errs<-srv.Serve(l)}(ln)
  }
  for range listeners {if err:=<-errs;err!=nil && !strings.Contains(err.Error(),"Server closed"){log.Print(err)}}
}
