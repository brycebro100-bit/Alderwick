extends RefCounted

const TRIM = ["54ebde","ffab73","9f91ff","54ebde","9f91ff","ffab73"]
const WIDTHS = [5.4,5.7,4.45,5.1,5.55,5.4]
const HEIGHTS = [2.7,2.5,3.2,2.4,2.6,2.45]
const DEPTH = 3.45

# Where the workplace name sign sits, relative to the site: on the floating upper shell.
static func sign_offset(i):
	var h = HEIGHTS[i]
	return Vector3(-1.45,0.24+h*0.88,DEPTH/2+0.22)

# Futuristic pavilion: recessed glass ground floor, a floating shell ringed by light seams,
# a glass roof dome, side fins and a column-supported entrance canopy.
static func lab(w,x,z,i):
	var width = WIDTHS[i]
	var h = HEIGHTS[i]
	var trim = TRIM[i]
	var col = ["58747b","727282","697589","758a81","78798d","6d8384"][i]
	var f = z+DEPTH/2
	w.piece(Vector3(x,0.12,z),Vector3(width+0.7,0.24,DEPTH+0.6),"4d6572","rounded")
	var low = h*0.66
	w.piece(Vector3(x,0.24+low/2,z),Vector3(width-0.3,low,DEPTH-0.3),"344e63","rounded")
	for j in 9:
		w.piece(Vector3(x-(width-0.6)/2+j*(width-0.6)/8,0.24+low/2,f-0.13),Vector3(0.05,low,0.05),"adc3c7","smooth")
	var y2 = 0.24+low
	var shell = h*0.44
	w.piece(Vector3(x,y2+shell/2,z),Vector3(width+0.3,shell,DEPTH+0.3),col,"rounded")
	w.piece(Vector3(x,y2+0.02,z),Vector3(width+0.36,0.05,DEPTH+0.36),trim,"rounded")
	w.piece(Vector3(x,y2+shell-0.04,z),Vector3(width+0.36,0.04,DEPTH+0.36),trim,"rounded")
	w.piece(Vector3(x+0.6,y2+shell/2,f+0.1),Vector3(width-1.9,shell*0.34,0.12),"405f72","rounded")
	var top = y2+shell
	w.piece(Vector3(x,top+0.05,z),Vector3(width+0.12,0.1,DEPTH+0.12),"d8ded9","rounded")
	w.piece(Vector3(x+width*0.14,top+0.1,z-0.25),Vector3(width*0.46,1.25,DEPTH*0.55),"405f72","dome")
	for side in [-1,1]:
		for j in 4:
			w.piece(Vector3(x+side*(width/2+0.12),0.24+h*0.46,z-1.2+j*0.8),Vector3(0.08,h*0.86,0.3),"b7c5c7","rounded")
	# Entrance: twin columns, a canopy with a glowing underside, and a lit glass door.
	for side in [-1,1]:
		w.piece(Vector3(x+side*0.85,1.0,f+0.45),Vector3(0.15,2.0,0.15),"d8ded9","smooth")
	w.piece(Vector3(x,2.06,f+0.38),Vector3(2.1,0.14,1.15),"b7c5c7","rounded")
	w.piece(Vector3(x,1.985,f+0.38),Vector3(1.96,0.02,1.02),trim,"rounded")
	w.b(x,1.0,f-0.1,1.1,1.9,0.08,"344657")
	w.b(x,1.0,f-0.05,0.04,1.7,0.03,trim)
	var px = x+width*0.34
	w.piece(Vector3(px,0.24,f+0.22),Vector3(1.05,0.32,0.36),"4d6572","rounded")
	for j in 5:
		w.piece(Vector3(px-0.38+j*0.19,0.45+0.03*(j%2),f+0.22),Vector3(0.25,0.25,0.24),"658c71","ball")
	if i==1:
		w.add_child(w.turbine)
		w.turbine.position = Vector3(x-1.4,top+0.85,z)
		w.limb(w.turbine,Vector3.ZERO,Vector3(0.32,0.32,0.32),"475c6b","ball")
		for j in 3:
			var rotor = Node3D.new()
			w.turbine.add_child(rotor)
			rotor.rotation.z = j*TAU/3
			w.limb(rotor,Vector3(0,0.43,0),Vector3(0.16,0.8,0.09),trim)
	if i==2:
		w.piece(Vector3(x-1.2,top+1.1,z),Vector3(0.12,2.25,0.12),"67879a","smooth")
		for j in 3: w.piece(Vector3(x-1.2,top+0.65+j*0.48,z),Vector3(1.3-j*0.28,0.06,1.3-j*0.28),trim,"smooth")

static func skyline(w):
	for j in 5:
		var x = [-17,-9,0,10,19][j]
		var h = [9.3,12.4,16.4,10.7,8.8][j]
		var z = -18.7
		w.piece(Vector3(x,h/2,z),Vector3(2.65,h,2.16),"526779","rounded")
		w.b(x,h*0.52,z+1.11,2.30,h*0.86,0.1,"354f65")
		for n in int(h/0.78):
			w.b(x,0.63+0.75*n,z+1.18,2.19,0.105,0.07,"77a9b7")
		w.b(x+1.12,h*0.55,z+1.2,0.065,h*0.87,0.07,TRIM[j])
		w.b(x,h+0.14,z,2.96,0.28,2.36,"afbfc3")
		w.piece(Vector3(x,h+0.56,z),Vector3(1.45,0.67,1.45),"688695","cyl")
		w.b(x,h+1.12,z,0.065,0.82,0.065,TRIM[j])
		for level in [0.46,0.72]:
			w.b(x,h*level,z,3.02,0.22,2.55,"afbfc3")
			w.b(x,h*level+0.16,z+1.21,2.87,0.14,0.08,"486773")
		for bay in 3:
			w.b(x-0.82+bay*0.81,h*0.56,z+1.21,0.038,h*0.77,0.036,"77929e")
		w.b(x-0.33,h+0.73,z,0.84,0.95,1.08,"526779")
		w.b(x-0.33,h+1.22,z,1.02,0.10,1.21,"9bb5c0")
	for j in 2:
		var from_x = [-9,0][j]
		var to_x = [0,10][j]
		w.b((from_x+to_x)/2,7.12,-18.7,to_x-from_x,0.84,0.88,"75969f")
		w.b((from_x+to_x)/2,6.79,-18.2,to_x-from_x,0.055,0.055,"54ebde")


