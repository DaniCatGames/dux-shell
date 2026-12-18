package xkb

import (
	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-shell/core/internal/xkb"
)

func HandleRequest(conn *ipc.ConnWriter, req ipc.Request) {
	switch req.Method {
	case "xkb.registry":
		reg, err := xkb.Load()
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, reg)
	case "xkb.describe":
		reg, err := xkb.Load()
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, reg.Describe(params.StringSlice(req.Params, "layouts"), params.StringSlice(req.Params, "variants")))
	default:
		conn.RespondError(req.ID, "unknown method: "+req.Method)
	}
}
