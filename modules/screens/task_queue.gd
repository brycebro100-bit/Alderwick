extends "res://modules/screens/screen.gd"
## Follow-up tasks waiting for one resident. Saved queues pause after a restart until resumed.

var resident = -1
var index = 0
var clear_armed = false

func keys(): return [KEY_UP,KEY_DOWN,KEY_X,KEY_C,KEY_R]

func open_for(resident_id):
	resident = resident_id
	index = 0
	clear_armed = false
	return open()

func tasks(): return starnet.queued_tasks_for(resident)

func list_entries():
	var rows = tasks()
	var labels = []
	for i in rows.size(): labels.append("%02d  %s" % [i+1,str(rows[i]).replace("\n"," ")])
	return labels

func list_index(): return index

func list_select(value):
	index = clampi(value,0,maxi(0,tasks().size()-1))
	clear_armed = false
	note = ""

func key(code):
	var rows = tasks()
	if code in [KEY_UP,KEY_DOWN]:
		index = step(index,code,rows.size())
		clear_armed = false
		note = ""
	elif code==KEY_X:
		if rows.is_empty(): note = "The queue is empty."
		else:
			note = starnet.remove_queued_task(resident,clampi(index,0,rows.size()-1))
			index = clampi(index,0,maxi(0,tasks().size()-1))
		clear_armed = false
	elif code==KEY_C:
		if rows.is_empty(): note = "The queue is already empty."
		elif clear_armed:
			note = starnet.clear_queued_tasks(resident)
			index = 0
			clear_armed = false
		else:
			clear_armed = true
			note = "Press C again to clear all %d queued tasks." % rows.size()
	elif code==KEY_R:
		note = starnet.retry_queued_tasks(resident)
		clear_armed = false

func copy():
	var rows = tasks()
	index = clampi(index,0,maxi(0,rows.size()-1))
	var body = ""
	if rows.is_empty():
		body = "No follow-up tasks are waiting for %s. Submit another task while they are busy and it will be added here." % starnet.name_of(resident)
	else:
		body = "Resident: %s\nPosition: %d of %d\n\n%s" % [starnet.name_of(resident),index+1,rows.size(),str(rows[index])]
		var problem = starnet.task_queue_error(resident)
		if problem!="": body += "\n\nWaiting to retry: %s\nPress R to resume when the resident is free and the current limits allow it." % problem
	if starnet.task_queue_storage_error!="": body += "\n\nQueue storage: %s" % starnet.task_queue_storage_error
	return {"title":starnet.name_of(resident)+" · Task queue","subtitle":"%d saved follow-up task%s" % [rows.size(),"" if rows.size()==1 else "s"],
		"body":with_note(body),"hint":"↑ / ↓   Select     X   Remove selected     C   Clear queue%s     R   Resume blocked item     Esc   Close" % (" (press twice to confirm)" if clear_armed else "")}
