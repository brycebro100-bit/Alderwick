extends RefCounted
## A small QR code maker: byte mode, error correction level M, versions 1 to 6 (up to 106 bytes), best of the 8 masks.
## matrix(text) returns rows of bools (true = dark) without the blank border, or [] when the text does not fit.

# [data codewords per block, error-correction codewords per block, blocks], index = version - 1
const BLOCKS = [[16,10,1],[28,16,1],[44,26,1],[32,18,2],[43,24,2],[27,16,4]]
const ALIGN = [0,18,22,26,30,34]    # the one extra alignment pattern's centre; version 1 has none

static var exp_table = []
static var log_table = []

static func field():
	if not exp_table.is_empty(): return
	exp_table.resize(512)
	log_table.resize(256)
	var x = 1
	for i in 255:
		exp_table[i] = x
		log_table[x] = i
		x <<= 1
		if x>255: x ^= 0x11D
	for i in range(255,512): exp_table[i] = exp_table[i-255]

static func mul(a,b):
	return 0 if a==0 or b==0 else exp_table[log_table[a]+log_table[b]]

## The remainder of data divided by the generator of the given degree: the error-correction codewords.
static func remainder(data,degree):
	field()
	var divisor = []
	divisor.resize(degree)
	divisor.fill(0)
	divisor[degree-1] = 1
	var root = 1
	for i in degree:
		for j in degree:
			divisor[j] = mul(divisor[j],root)
			if j+1<degree: divisor[j] ^= divisor[j+1]
		root = mul(root,2)
	var result = []
	result.resize(degree)
	result.fill(0)
	for b in data:
		var factor = b ^ result.pop_front()
		result.append(0)
		for i in degree: result[i] ^= mul(divisor[i],factor)
	return result

static func codewords(bytes,version):
	var info = BLOCKS[version-1]
	var capacity = info[0]*info[2]
	var bits = []
	for value in [[4,4],[bytes.size(),8]]+bytes.map(func(b): return [b,8]):
		for i in range(value[1]-1,-1,-1): bits.append((value[0]>>i)&1)
	for i in mini(4,capacity*8-bits.size()): bits.append(0)
	while bits.size()%8!=0: bits.append(0)
	var data = []
	for i in range(0,bits.size(),8):
		var b = 0
		for j in 8: b = (b<<1)|bits[i+j]
		data.append(b)
	var pad = 0xEC
	while data.size()<capacity:
		data.append(pad)
		pad = 0x11 if pad==0xEC else 0xEC
	var blocks = []
	var checks = []
	for k in info[2]:
		var part = data.slice(k*info[0],(k+1)*info[0])
		blocks.append(part)
		checks.append(remainder(part,info[1]))
	var out = []
	for i in info[0]:
		for part in blocks: out.append(part[i])
	for i in info[1]:
		for check in checks: out.append(check[i])
	return out

static func format_bits(mask):
	var data = mask     # error correction level M is 00
	var rem = data
	for i in 10: rem = (rem<<1) ^ ((rem>>9)*0x537)
	return ((data<<10)|rem) ^ 0x5412

static func masked(mask,x,y):
	match mask:
		0: return (x+y)%2==0
		1: return y%2==0
		2: return x%3==0
		3: return (x+y)%3==0
		4: return (x/3+y/2)%2==0
		5: return x*y%2+x*y%3==0
		6: return (x*y%2+x*y%3)%2==0
	return ((x+y)%2+x*y%3)%2==0

## The finished grid for one mask. Functions: which modules are fixed patterns, not data.
static func build(version,words,mask):
	var size = version*4+17
	var grid = []
	var fixed = []
	for y in size:
		grid.append([])
		fixed.append([])
		for x in size:
			grid[y].append(false)
			fixed[y].append(false)
	var put = func(x,y,dark):
		grid[y][x] = dark
		fixed[y][x] = true
	for center in [[3,3],[size-4,3],[3,size-4]]:
		for dy in range(-4,5):
			for dx in range(-4,5):
				var x = center[0]+dx
				var y = center[1]+dy
				if x<0 or y<0 or x>=size or y>=size: continue
				var d = maxi(absi(dx),absi(dy))
				put.call(x,y,d!=2 and d!=4)
	for i in range(8,size-8):
		put.call(6,i,i%2==0)
		put.call(i,6,i%2==0)
	if version>1:
		for dy in range(-2,3):
			for dx in range(-2,3): put.call(size-7+dx,size-7+dy,maxi(absi(dx),absi(dy))!=1)
	# the format areas are reserved now and written below
	for i in 9:
		fixed[8][i] = true
		fixed[i][8] = true
	for i in 8:
		fixed[8][size-1-i] = true
		fixed[size-1-i][8] = true
	put.call(8,size-8,true)
	var at = 0
	var right = size-1
	while right>=1:
		if right==6: right = 5
		for vert in size:
			for j in 2:
				var x = right-j
				var y = size-1-vert if ((right+1)&2)==0 else vert
				if not fixed[y][x]:
					var dark = at<words.size()*8 and ((words[at>>3]>>(7-(at&7)))&1)==1
					grid[y][x] = dark!=masked(mask,x,y)
					at += 1
		right -= 2
	var bits = format_bits(mask)
	var bit = func(i): return ((bits>>i)&1)==1
	for i in 6: grid[i][8] = bit.call(i)
	grid[7][8] = bit.call(6)
	grid[8][8] = bit.call(7)
	grid[8][7] = bit.call(8)
	for i in range(9,15): grid[8][14-i] = bit.call(i)
	for i in 8: grid[8][size-1-i] = bit.call(i)
	for i in range(8,15): grid[size-15+i][8] = bit.call(i)
	return grid

## Lower is better: long runs, 2x2 blocks, finder-like patterns and an unbalanced dark share.
static func penalty(grid):
	var size = grid.size()
	var total = 0
	var dark = 0
	for pass_index in 2:
		for a in size:
			var run = 0
			var last = false
			var line = []
			for b in size:
				var cell = grid[a][b] if pass_index==0 else grid[b][a]
				line.append(cell)
				if cell: dark += 1
				if b>0 and cell==last: run += 1
				else:
					if run>=5: total += 3+run-5
					run = 1
				last = cell
			if run>=5: total += 3+run-5
			for b in range(0,size-10):
				var hit = true
				for k in 11:
					var want = [true,false,true,true,true,false,true,false,false,false,false][k]
					if line[b+k]!=want:
						hit = false
						break
				if not hit:
					hit = true
					for k in 11:
						var want = [false,false,false,false,true,false,true,true,true,false,true][k]
						if line[b+k]!=want:
							hit = false
							break
				if hit: total += 40
	for y in size-1:
		for x in size-1:
			if grid[y][x]==grid[y][x+1] and grid[y][x]==grid[y+1][x] and grid[y][x]==grid[y+1][x+1]: total += 3
	var cells = size*size
	var k = int(ceil(absf(dark*20.0-cells*10.0)/cells))-1
	return total+maxi(k,0)*10

static func matrix(text):
	var bytes = Array(text.to_utf8_buffer())
	for version in range(1,7):
		var info = BLOCKS[version-1]
		if bytes.size()>(info[0]*info[2]*8-12)/8: continue
		var words = codewords(bytes,version)
		var best = []
		var best_score = -1
		for mask in 8:
			var grid = build(version,words,mask)
			var score = penalty(grid)
			if best_score<0 or score<best_score:
				best = grid
				best_score = score
		return best
	return []
