extends "res://modules/screens/screen.gd"
## The phone link: a QR code holding the remote-access address and token.

const Qr = preload("res://qr_code.gd")

var cache = {"link":"","grid":[]}

func open(_text=""):
	if starnet.remote.phone_link()=="": return "Turn on remote access first, set to your network or to Tailscale. This PC only has no link for a phone."
	return super()

func copy():
	var remote = starnet.remote
	var body = "1. Point your phone's camera at the code and open the link.\n2. The phone will warn about the certificate. It is Alderwick's own. Compare the fingerprint below, then choose Advanced and continue.\n3. The page signs itself in. Then you can send tasks, approve or deny cards and cancel runs."
	body += "\n\n" + ("This works from anywhere. Tailscale must be running on the phone, signed in to the same account." if remote.anywhere else "This works only on the same Wi-Fi. To use it from anywhere, turn on Tailscale in Features.")
	body += "\n\nAnyone who sees this code can control Alderwick while remote access is on. Do not share a picture of it, and turn remote access off when you are done.\n\nCertificate SHA-256\n"+remote.fingerprint
	return {"title":"Phone link","subtitle":remote.status_line(),"body":body,"hint":"Esc   Close"}

## Draws the QR code at the right of the panel; 0 when the link does not fit a code.
func aside(r,top):
	var link = starnet.remote.phone_link()
	if cache.link!=link: cache = {"link":link,"grid":Qr.matrix(link)}
	var grid = cache.grid
	if grid.is_empty(): return 0
	var cell = 7
	var side = (grid.size()+8)*cell
	var origin = Vector2(r.end.x-side-30,top)
	town.ui.draw_rect(Rect2(origin,Vector2(side,side)),Color.WHITE)
	for y in grid.size():
		for x in grid.size():
			if grid[y][x]: town.ui.draw_rect(Rect2(origin+Vector2((x+4)*cell,(y+4)*cell),Vector2(cell,cell)),Color.BLACK)
	return side
