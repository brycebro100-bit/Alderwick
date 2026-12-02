extends RefCounted
## Picks the right implementation for a saved channel.

const Discord = preload("res://discord_channel.gd")
const Slack = preload("res://slack_channel.gd")
const Telegram = preload("res://telegram_channel.gd")
const Matrix = preload("res://matrix_channel.gd")
const Signal_ = preload("res://signal_channel.gd")
const KINDS = {"discord":"Discord","discord-inbox":"Discord","slack":"Slack","telegram":"Telegram","matrix":"Matrix","signal":"Signal"}

static func platform(kind): return KINDS.get(kind,"")
static func is_group(entry): return entry.get("kind")=="signal" and Signal_.is_group(entry.get("channel_id"))
## The destination in an approval title. A group's long ID is shortened here and shown in full beside the message.
static func title(entry):
	if is_group(entry): return "Signal GROUP · %s · …%s" % [entry.name.left(24),entry.channel_id.right(10)]
	return "%s · %s · %s" % [platform(entry.kind),entry.name.left(24),entry.channel_id]
static func can_send(kind): return kind in ["discord","slack","telegram","matrix","signal"]
static func can_read(kind): return kind in ["discord-inbox","slack","telegram","matrix","signal"]
## Reading these consumes the messages at the service. Only the watcher reads them, one chat per account,
## and residents are served from the saved inbox.
static func drained(kind): return kind in ["telegram","signal"]
## A Discord inbox may send reviewed reply drafts when it was set up for replies; residents cannot send through it.
static func can_send_draft(entry): return can_send(entry.get("kind")) or entry.get("kind")=="discord-inbox" and entry.get("reply_as","")!=""

## The message exactly as it will be sent, or "" when it may not be sent.
static func message(kind,value):
	var text = Discord.message(value)
	if kind=="slack" and not Slack.safe_message(text): return ""
	return text

static func sender(entry,text,receipts):
	match entry.kind:
		"slack": return Slack.Send.new(entry,text,receipts)
		"telegram": return Telegram.Send.new(entry,text,receipts)
		"matrix": return Matrix.Send.new(entry,text,receipts)
		"signal": return Signal_.Send.new(entry,text,receipts)
		"discord-inbox": return Discord.Reply.new(entry,text,receipts)
	return Discord.new(entry,text,receipts)

## before pages backwards; since is the saved checkpoint, which only Telegram needs.
static func reader(entry,count,before="",since=""):
	match entry.get("kind"):
		"slack": return Slack.Inbox.new(entry,count,before)
		"telegram": return Telegram.Inbox.new(entry,since)
		"matrix": return Matrix.Inbox.new(entry,count,before)
		"signal": return Signal_.Inbox.new(entry)
	return Discord.Inbox.new(entry,count,before)
