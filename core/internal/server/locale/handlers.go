package locale

import (
	"errors"
	"fmt"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/models"
	"github.com/godbus/dbus/v5"
)

// respondSet reports a dismissed polkit prompt as success false, not an error: the user chose it.
// localed can't tell it apart from a denial by policy.
func respondSet(conn *ipc.ConnWriter, req ipc.Request, err error) {
	var dbusErr dbus.Error
	switch {
	case err == nil:
		conn.Respond(req.ID, models.SuccessResult{Success: true})
	case errors.As(err, &dbusErr) && dbusErr.Name == "org.freedesktop.DBus.Error.AccessDenied":
		conn.Respond(req.ID, models.SuccessResult{Success: false})
	default:
		conn.RespondError(req.ID, err.Error())
	}
}

func HandleRequest(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	switch req.Method {
	case "locale.getState":
		conn.Respond(req.ID, m.GetState())
	case "locale.listLocales":
		handleListLocales(conn, req, m)
	case "locale.setLocale":
		handleSetLocale(conn, req, m)
	case "locale.setX11Keyboard":
		handleSetX11Keyboard(conn, req, m)
	case "locale.subscribe":
		models.StreamSubscription(conn, req, m, fmt.Sprintf("client-%p", conn), false)
	default:
		conn.RespondError(req.ID, "unknown method: "+req.Method)
	}
}

func handleListLocales(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	locales, err := m.ListLocales()
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, locales)
}

func handleSetX11Keyboard(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	layout, err := params.String(req.Params, "layout")
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	k := Keyboard{
		Layout:  layout,
		Model:   params.StringOpt(req.Params, "model", ""),
		Variant: params.StringOpt(req.Params, "variant", ""),
		Options: params.StringOpt(req.Params, "options", ""),
	}
	respondSet(conn, req, m.SetX11Keyboard(k))
}

func handleSetLocale(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	raw, ok := req.Params["locale"].(map[string]any)
	if !ok {
		conn.RespondError(req.ID, "locale must be an object")
		return
	}
	vars := make(map[string]string, len(raw))
	for k, v := range raw {
		s, ok := v.(string)
		if !ok {
			conn.RespondError(req.ID, fmt.Sprintf("%s must be a string", k))
			return
		}
		vars[k] = s
	}
	respondSet(conn, req, m.SetLocale(vars))
}
