extends RefCounted
class_name CityCollisionProfiles

## Boxes in normalized source-model bounds (X/Y/Z, min then max).
## Measured from prepared mesh cross-sections; no GLB or placement edits.
## Floor slabs/curbs are traversable. Roofs retain their real height.
const BOXES := {
	"gas": [
		[.27, .02, .09, .995, .66, .265], # shop, closed doors
		[.295, .02, .24, .36, .32, .31], # shop-front cabinet
		[.445, .73, .275, .865, .85, .88], # canopy
		[.55, .02, .52, .63, .32, .59], # pump/island
		[.55, .02, .665, .63, .35, .78],
		[.755, .02, .695, .85, .35, .81],
		[.555, .02, .555, .578, .75, .575], # canopy columns
		[.555, .02, .775, .578, .75, .795],
		[.79, .02, .785, .81, .75, .805],
		[.01, .02, .53, .13, .97, .58], # price sign and protective posts
	],
	"auto_shop": [
		[.005, .0, .01, .995, .72, .065], # back wall
		[.005, .0, .06, .06, .72, .965], # side walls
		[.91, .0, .06, .995, .72, .965],
		[.06, .0, .06, .91, .22, .22], # existing rear workshop equipment
		[.005, .0, .935, .245, .72, .97], # closed door/front wall
		[.445, .0, .935, .49, .72, .97], # pier between open bays
		[.70, .0, .935, .995, .72, .97], # office/closed front
		[.005, .65, .01, .995, 1.0, .99], # lintel and roof
	],
	"stop": [
		[.38, 0, .32, .62, .73, .67],
		[0, .68, .32, 1, 1, .67],
	],
	"speed": [
		[.38, 0, .30, .62, .73, .69],
		[0, .68, .46, 1, 1, .63],
	],
	"signal": [
		[.43, 0, .09, .66, .96, .40], # base, pole and control box
		[.08, 0, .04, .84, .09, .52], # plinth
		[.48, .39, .18, .86, .64, .83], # crossing signal
		[0, .64, .46, .41, 1, 1], # traffic head
	],
	"street_sign": [
		[.39, 0, .33, .61, .12, .64],
		[.45, .12, .41, .55, 1, .56],
		[.25, .46, .46, .70, .71, .73],
		[0, .84, 0, 1, 1, 1],
	],
}

static func boxes(key: String, raw: AABB, transform: Transform3D) -> Array[AABB]:
	var result: Array[AABB] = []
	for bounds: Array in BOXES.get(key, []):
		var low := Vector3(bounds[0], bounds[1], bounds[2])
		var high := Vector3(bounds[3], bounds[4], bounds[5])
		result.append(transform * AABB(raw.position + raw.size * low, raw.size * (high - low)))
	return result
