/* SPDX-License-Identifier: MIT
 *
 * Copyright (C) 2018-2019 Jason A. Donenfeld <Jason@zx2c4.com>. All Rights Reserved.
 */

package main

// #include <stdint.h>
// #include <stdlib.h>
// #include <sys/types.h>
// static void callLogger(uintptr_t func, uintptr_t ctx, int level, const char *msg)
// {
// 	((void(*)(void *, int, const char *))func)((void *)ctx, level, msg);
// }
import "C"

import (
	"errors"
	"fmt"
	"math"
	"os"
	"os/signal"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unsafe"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
)

var (
	loggerFunc atomic.Uintptr
	loggerCtx  atomic.Uintptr
)

type CLogger int

func cstring(s string) *C.char {
	b, err := unix.BytePtrFromString(s)
	if err != nil {
		b := [1]C.char{}
		return &b[0]
	}
	return (*C.char)(unsafe.Pointer(b))
}

func (l CLogger) Printf(format string, args ...any) {
	fn := loggerFunc.Load()
	if fn == 0 {
		return
	}
	C.callLogger(C.uintptr_t(fn), C.uintptr_t(loggerCtx.Load()), C.int(l), cstring(fmt.Sprintf(format, args...)))
}

type tunnelHandle struct {
	*device.Device
	*device.Logger
}

var (
	tunnelHandlesMu sync.Mutex
	tunnelHandles   = make(map[int32]tunnelHandle)
)

func init() {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, unix.SIGUSR2)
	go func() {
		buf := make([]byte, os.Getpagesize())
		for range signals {
			n := runtime.Stack(buf[:len(buf)-1], true)
			buf[n] = 0
			if fn := loggerFunc.Load(); fn != 0 {
				C.callLogger(C.uintptr_t(fn), C.uintptr_t(loggerCtx.Load()), 0, (*C.char)(unsafe.Pointer(&buf[0])))
			}
		}
	}()
}

//export wgSetLogger
func wgSetLogger(context, loggerFn uintptr) {
	loggerCtx.Store(context)
	loggerFunc.Store(loggerFn)
}

//export wgTurnOn
func wgTurnOn(settings *C.char, tunFd int32) int32 {
	logger := &device.Logger{
		Verbosef: CLogger(0).Printf,
		Errorf:   CLogger(1).Printf,
	}
	dupTunFd, err := unix.Dup(int(tunFd))
	if err != nil {
		logger.Errorf("Unable to dup tun fd: %v", err)
		return -1
	}

	err = unix.SetNonblock(dupTunFd, true)
	if err != nil {
		logger.Errorf("Unable to set tun fd as non blocking: %v", err)
		unix.Close(dupTunFd)
		return -1
	}
	tunDev, err := tun.CreateTUNFromFile(os.NewFile(uintptr(dupTunFd), "/dev/tun"), 0)
	if err != nil {
		logger.Errorf("Unable to create new tun device from fd: %v", err)
		unix.Close(dupTunFd)
		return -1
	}
	logger.Verbosef("Attaching to interface")
	dev := device.NewDevice(tunDev, conn.NewStdNetBind(), logger)

	err = dev.IpcSet(C.GoString(settings))
	if err != nil {
		logger.Errorf("Unable to set IPC settings: %v", err)
		dev.Close()
		return -1
	}

	dev.Up()
	logger.Verbosef("Device started")

	tunnelHandlesMu.Lock()
	defer tunnelHandlesMu.Unlock()

	var i int32
	for i = 0; i < math.MaxInt32; i++ {
		if _, exists := tunnelHandles[i]; !exists {
			break
		}
	}
	if i == math.MaxInt32 {
		dev.Close()
		return -1
	}
	tunnelHandles[i] = tunnelHandle{dev, logger}
	return i
}

//export wgTurnOff
func wgTurnOff(handle int32) {
	tunnelHandlesMu.Lock()
	dev, ok := tunnelHandles[handle]
	if ok {
		delete(tunnelHandles, handle)
	}
	tunnelHandlesMu.Unlock()
	if !ok {
		return
	}
	dev.Close()
}

//export wgSetConfig
func wgSetConfig(handle int32, settings *C.char) int64 {
	tunnelHandlesMu.Lock()
	dev, ok := tunnelHandles[handle]
	tunnelHandlesMu.Unlock()
	if !ok {
		return 0
	}
	err := dev.IpcSet(C.GoString(settings))
	if err != nil {
		dev.Errorf("Unable to set IPC settings: %v", err)
		var ipcErr *device.IPCError
		if errors.As(err, &ipcErr) {
			return ipcErr.ErrorCode()
		}
		return -1
	}
	return 0
}

//export wgGetConfig
func wgGetConfig(handle int32) *C.char {
	tunnelHandlesMu.Lock()
	dev, ok := tunnelHandles[handle]
	tunnelHandlesMu.Unlock()
	if !ok {
		return nil
	}
	settings, err := dev.IpcGet()
	if err != nil {
		return nil
	}
	return C.CString(settings)
}

//export wgBumpSockets
func wgBumpSockets(handle int32) {
	tunnelHandlesMu.Lock()
	dev, ok := tunnelHandles[handle]
	tunnelHandlesMu.Unlock()
	if !ok {
		return
	}
	go func() {
		for i := range 10 {
			err := dev.BindUpdate()
			if err == nil {
				dev.SendKeepalivesToPeersWithCurrentKeypair()
				return
			}
			dev.Errorf("Unable to update bind, try %d: %v", i+1, err)
			time.Sleep(time.Second / 2)
		}
		dev.Errorf("Gave up trying to update bind; tunnel is likely dysfunctional")
	}()
}

//export wgDisableSomeRoamingForBrokenMobileSemantics
func wgDisableSomeRoamingForBrokenMobileSemantics(handle int32) {
	tunnelHandlesMu.Lock()
	dev, ok := tunnelHandles[handle]
	tunnelHandlesMu.Unlock()
	if !ok {
		return
	}
	dev.DisableSomeRoamingForBrokenMobileSemantics()
}

//export wgVersion
func wgVersion() *C.char {
	info, ok := debug.ReadBuildInfo()
	if !ok {
		return C.CString("unknown")
	}
	for _, dep := range info.Deps {
		if dep.Path == "golang.zx2c4.com/wireguard" {
			parts := strings.Split(dep.Version, "-")
			if len(parts) == 3 && len(parts[2]) == 12 {
				return C.CString(parts[2][:7])
			}
			return C.CString(dep.Version)
		}
	}
	return C.CString("unknown")
}

func main() {}
