extends RefCounted
## How full the model's context window is for one conversation, kept honest:
## - measured: the provider's own count of the tokens in the latest request (shown plainly);
## - estimated: a measurement plus about one token per four characters said since, or a characters/4 guess when
##   the provider sent no count (shown with "~");
## - calibrating: nothing has been measured yet, so no fill is claimed.
## A model whose context size is not known gets no bar at all.

const WARN = 0.75
const CRIT = 0.90
const MSG_OVERHEAD = 4    # rough framing tokens per message
const COLOURS = {"ok":"7aebe1","warn":"ffc65e","crit":"ff8a7a","calibrating":"8fb0b8","unknown":"8fb0b8"}

static func estimate(text) -> int:
	return ceili(str(text).length()/4.0)

## 850 -> "850", 64000 -> "64k", 1500000 -> "1.5M".
static func short(n) -> String:
	n = maxi(0,int(n))
	if n<1000: return str(n)
	var unit = ["k",1000.0] if n<1000000 else ["M",1000000.0]
	var v = n/unit[1]
	return (("%.1f" % v).trim_suffix(".0") if v<10 else str(roundi(v)))+unit[0]

## 200000 -> "200,000".
static func grouped(n) -> String:
	var digits = str(maxi(0,int(n)))
	var out = ""
	while digits.length()>3:
		out = ","+digits.right(3)+out
		digits = digits.left(-3)
	return digits+out

## The conversation's size: {used, measured} or {} when nothing has been measured.
## live is the size of a request still in flight ({} when none); rows are the saved messages, where a reply carries
## the size of the request that produced it under "ctx".
static func reading(rows,live={}):
	if live is Dictionary and int(live.get("used",0))>0: return {"used":int(live.used),"measured":live.get("measured",false)==true}
	var grown = 0
	for i in range(rows.size()-1,-1,-1):
		var ctx = rows[i].get("ctx") if rows[i] is Dictionary else null
		if ctx is Dictionary and int(ctx.get("used",0))>0:
			return {"used":int(ctx.used)+grown,"measured":ctx.get("measured",false)==true and grown==0}
		grown += estimate(rows[i].get("text","") if rows[i] is Dictionary else "")+MSG_OVERHEAD
	return {}

## What the gauge shows: level is calibrating | unknown | ok | warn | crit.
static func snapshot(read,limit):
	limit = maxi(0,int(limit))
	var has = read is Dictionary and not read.is_empty()
	var used = int(read.used) if has else 0
	var tilde = "" if has and read.measured else "~"
	var s = {"used":used,"limit":limit,"measured":has and read.measured,"frac":0.0,"level":"calibrating","label":"","count":"","detail":""}
	if limit==0:
		s.level = "unknown"
		s.label = "context size unknown"
		s.detail = ("%s%s tokens in use. This model's context size is unknown." % [tilde,grouped(used)]) if has else "This model's context size is unknown."
	elif not has:
		s.label = "calibrating"
		s.detail = "Calibrating: nothing measured yet. The bar fills after the first reply. This model holds %s tokens." % grouped(limit)
	else:
		s.frac = clampf(float(used)/limit,0.0,1.0)
		s.level = "crit" if s.frac>=CRIT else ("warn" if s.frac>=WARN else "ok")
		s.label = "%s%s / %s" % [tilde,short(used),short(limit)]
		s.count = "%s of %s tokens" % [("about "+grouped(used)) if tilde!="" else grouped(used),grouped(limit)]
		s.detail = s.count+" (%d%%%s)" % [roundi(s.frac*100),", measured on the last reply" if tilde=="" else ", estimated"]
	s.colour = Color(COLOURS[s.level])
	return s
