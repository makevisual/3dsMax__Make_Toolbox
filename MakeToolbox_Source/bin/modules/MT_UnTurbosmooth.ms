/*
--**********************************************************************************--
--                                                                                  --
--                                   UnTurbosmooth                                  --
--                                                                                  --
--**********************************************************************************--

#NAME: UnTurbosmooth
#VERSION: 1.0
#LAST UPDATED: 2026.12.18

#DESCRIPTION:
A utility to reverse the Turbosmooth process on a collapsed editable poly

#INSTRUCTIONS:
Pick an editable poly object, set the number of levels you want to revert, and click Un-Turbosmooth button. Optionally, user can choose to work directly on the selected object or on a copy.
For more details, visit: TODO FOR THIS TOOL -> https://makevisual.com/brain/mediawiki/index.php?title=MakeToolbox_UnTurbosmooth

#CREDITS:
    #Author: David Almeida (david.almeida@makevisual.com)

#HISTORY:
    - v1.0 (2026.12.18): Initial development and integration into MakeToolbox.

--**********************************************************************************--
*/
UnTurbosmoothToolModuleVer = 1.0
try(removeSubRollout MakeToolbox.theSubrollout UnTurbosmoothToolModule)catch()

-- creates the UI
rollout UnTurbosmoothToolModule ("UnTurbosmooth " + (UnTurbosmoothToolModuleVer as string))
(	
	local
	LABEL_UNKNOWN = 0,
	LABEL_ORIGINAL = 1,		-- an original vertex moved by the smoothing
	LABEL_EDGE = 2,			-- an edge point
	LABEL_FACE = 3,			-- a face point
	DEFAULT_TOLERANCE = 1.0e-4,	-- relative to the bounding box diagonal
	MAX_LEVELS = 10,
	ALL_LEVELS_LIMIT = 99,		-- what "0 levels" means: keep going until a level fails
	lastReport = "",
	lastLabels = #()			-- vertex labels of the last unsubdivideOnce call

	-- Mesh data is a Dictionary with these keys:
	--   #positions     object-space point3 per vertex
	--   #faces         per face: array of vertex indices
	--   #matIds, #smoothGroups   per face
	--   #mapChannels   channel numbers that are supported
	--   #mapVerts      per channel: array of map vertex values
	--   #mapFaces      per channel: per face, array of map vertex indices
	function makeMeshData =
	(
		local meshData = Dictionary #name

		meshData[#positions] = #()
		meshData[#faces] = #()
		meshData[#matIds] = #()
		meshData[#smoothGroups] = #()
		meshData[#mapChannels] = #()
		meshData[#mapVerts] = #()
		meshData[#mapFaces] = #()
		meshData[#sourceVertex] = #()	-- coarse data only: the vertex of the finer mesh each vertex came from
		meshData
	)

	function cornerAt cornerIndex step =
	(
		local wrappedCorner = cornerIndex + step
		while wrappedCorner > 4 do wrappedCorner -= 4
		wrappedCorner
	)

	function readPoly sourceNode =
	(
		local
		polyObject = sourceNode.baseObject,
		vertexCount = polyop.getNumVerts polyObject,
		faceCount = polyop.getNumFaces polyObject,
		meshData = makeMeshData()

		meshData[#positions] = polyop.getVerts polyObject #{1..vertexCount}
		meshData[#faces] = for faceIndex = 1 to faceCount collect polyop.getFaceVerts polyObject faceIndex
		meshData[#matIds] = for faceIndex = 1 to faceCount collect polyop.getFaceMatID polyObject faceIndex
		meshData[#smoothGroups] = for faceIndex = 1 to faceCount collect polyop.getFaceSmoothGroup polyObject faceIndex

		for channel = -2 to (polyop.getNumMaps polyObject) - 1 where polyop.getMapSupport polyObject channel do
		(
			local
			mapVertexCount = polyop.getNumMapVerts polyObject channel,
			channelVerts = for i = 1 to mapVertexCount collect polyop.getMapVert polyObject channel i,
			channelFaces = for faceIndex = 1 to faceCount collect polyop.getMapFace polyObject channel faceIndex

			append meshData[#mapChannels] channel
			append meshData[#mapVerts] channelVerts
			append meshData[#mapFaces] channelFaces
		)
		meshData
	)

	function buildVertexFaces meshData =
	(
		local
		faces = meshData[#faces],
		vertexFaces = for i = 1 to meshData[#positions].count collect #()

		for faceIndex = 1 to faces.count do
		(
			for vertexIndex in faces[faceIndex] do append vertexFaces[vertexIndex] faceIndex
		)
		vertexFaces
	)

	-- Connected pieces of the mesh, as arrays of face indices.
	function findComponents meshData vertexFaces =
	(
		local
		faces = meshData[#faces],
		faceComponent = for i = 1 to faces.count collect 0,
		components = #()

		for startFace = 1 to faces.count where faceComponent[startFace] == 0 do
		(
			local
			componentFaces = #(startFace),
			queueIndex = 1

			faceComponent[startFace] = components.count + 1
			while queueIndex <= componentFaces.count do
			(
				local faceIndex = componentFaces[queueIndex]
				queueIndex += 1
				for vertexIndex in faces[faceIndex] do
				(
					for neighbourFace in vertexFaces[vertexIndex] where faceComponent[neighbourFace] == 0 do
					(
						faceComponent[neighbourFace] = components.count + 1
						append componentFaces neighbourFace
					)
				)
			)
			append components componentFaces
		)
		components
	)

	-- Every quad of one subdivision step reads original, edge, face, edge around its corners.
	-- Spreads that pattern from one seed corner. Returns false on a contradiction.
	function labelComponent meshData vertexFaces componentFaces seedFace seedCorner labels =
	(
		local
		faces = meshData[#faces],
		faceQueue = #(seedFace),
		queueIndex = 1,
		isConsistent = true

		-- A TurboSmooth result is all quads; triangles or n-gons mean there is nothing left to peel.
		if faces[seedFace].count != 4 do return false

		for faceIndex in componentFaces do
		(
			for vertexIndex in faces[faceIndex] do labels[vertexIndex] = LABEL_UNKNOWN
		)
		labels[faces[seedFace][seedCorner]] = LABEL_ORIGINAL

		while isConsistent and queueIndex <= faceQueue.count do
		(
			local
			faceVertices = faces[faceQueue[queueIndex]],
			originalCorner = 0

			queueIndex += 1
			if faceVertices.count != 4 then
			(
				isConsistent = false
			)
			else
			(
				for k = 1 to 4 where originalCorner == 0 do
				(
					if labels[faceVertices[k]] == LABEL_ORIGINAL then originalCorner = k
					else if labels[faceVertices[k]] == LABEL_FACE then originalCorner = cornerAt k 2
				)
				if originalCorner > 0 do
				(
					for k = 1 to 4 do
					(
						local
							cornerOffset = k - originalCorner,
							expectedLabel = LABEL_EDGE,
							vertexIndex = faceVertices[k]

						if cornerOffset < 0 do cornerOffset += 4
						if cornerOffset == 0 then expectedLabel = LABEL_ORIGINAL
						else if cornerOffset == 2 then expectedLabel = LABEL_FACE

						if labels[vertexIndex] == LABEL_UNKNOWN then
						(
							labels[vertexIndex] = expectedLabel
							for neighbourFace in vertexFaces[vertexIndex] do append faceQueue neighbourFace
						)
						else if labels[vertexIndex] != expectedLabel then
						(
							isConsistent = false
						)
					)
				)
			)
		)
		isConsistent
	)

	-- Solves the coarse positions of one labelled component and checks them by
	-- subdividing again. Writes into solvedPositions; returns the largest error, or -1 if unsolvable.
	function solveComponent meshData vertexFaces componentVertices labels solvedPositions =
	(
		local
		faces = meshData[#faces],
		positions = meshData[#positions],
		originalVertices = #(),
		edgeVertices = #(),
		faceVertices = #(),
		edgeNeighbours = #(),		-- per original vertex: its edge points
		edgeOriginals = #(),		-- per edge point: its two original vertices
		edgeFacePoints = #(),		-- per edge point: its two face points
		borderEdgePoints = #{},		-- edge points on the mesh border (2 quads instead of 4)
		borderOriginals = #{},		-- original vertices on the mesh border
		borderEdges = #(),			-- per border original vertex: its two border edge points
		isSolvable = true,
		maxError = 0.0

		for vertexIndex in componentVertices do
		(
			case labels[vertexIndex] of
			(
				1: append originalVertices vertexIndex
				2: append edgeVertices vertexIndex
				3: append faceVertices vertexIndex
				default: isSolvable = false
			)
		)

		-- Edge points: interior ones touch 4 quads, 2 originals and 2 face points.
		for edgeVertex in edgeVertices while isSolvable do
		(
			local
			touchingOriginals = #(),
			touchingFacePoints = #()

			if vertexFaces[edgeVertex].count == 2 then borderEdgePoints[edgeVertex] = true
			else if vertexFaces[edgeVertex].count != 4 do isSolvable = false
			for faceIndex in vertexFaces[edgeVertex] do
			(
				local
				quadVertices = faces[faceIndex],
				cornerIndex = findItem quadVertices edgeVertex

				for step in #(1, 3) do
				(
					local neighbourVertex = quadVertices[cornerAt cornerIndex step]
					if labels[neighbourVertex] == LABEL_ORIGINAL then appendIfUnique touchingOriginals neighbourVertex
					else appendIfUnique touchingFacePoints neighbourVertex
				)
			)
			-- A border edge point sits between two quads of one coarse face, so it sees one face point.
			if touchingOriginals.count != 2 or touchingFacePoints.count != (if borderEdgePoints[edgeVertex] then 1 else 2) do isSolvable = false
			edgeOriginals[edgeVertex] = touchingOriginals
			edgeFacePoints[edgeVertex] = touchingFacePoints
		)
		if not isSolvable do return -1

		-- Local inverse: S = (n*V' - (4*sumE - sumF)/n) / (n - 3)
		for originalVertex in originalVertices do
		(
			local
			touchingFaces = vertexFaces[originalVertex],
			valence = touchingFaces.count,
			edgeSum = [0, 0, 0],
			faceSum = [0, 0, 0],
			neighbourEdges = #()

			for faceIndex in touchingFaces do
			(
				local
				quadVertices = faces[faceIndex],
				cornerIndex = findItem quadVertices originalVertex

				faceSum += positions[quadVertices[cornerAt cornerIndex 2]]
				appendIfUnique neighbourEdges quadVertices[cornerAt cornerIndex 1]
				appendIfUnique neighbourEdges quadVertices[cornerAt cornerIndex 3]
			)
			edgeNeighbours[originalVertex] = neighbourEdges
			local borderEdgesOfVertex = for edgeVertex in neighbourEdges where borderEdgePoints[edgeVertex] collect edgeVertex

			if borderEdgesOfVertex.count == 0 then
			(
				-- Interior vertex.
				if neighbourEdges.count != valence or valence < 3 do isSolvable = false
				for edgeVertex in neighbourEdges do edgeSum += positions[edgeVertex]

				if valence != 3 and isSolvable do
				(
					solvedPositions[originalVertex] = (valence * positions[originalVertex] - (4 * edgeSum - faceSum) / valence) / (valence - 3)
				)
			)
			else if borderEdgesOfVertex.count != 2 or neighbourEdges.count != valence + 1 then
			(
				isSolvable = false
			)
			else
			(
				-- Border vertex: its border edge points are midpoints, V' = (a + 6S + b) / 8 gives S = 2V' - (E1 + E2) / 2.
				-- A corner (one quad) is not moved by TurboSmooth.
				borderOriginals[originalVertex] = true
				borderEdges[originalVertex] = borderEdgesOfVertex
				if valence == 1 then
				(
					solvedPositions[originalVertex] = positions[originalVertex]
				)
				else
				(
					solvedPositions[originalVertex] = 2 * positions[originalVertex] - (positions[borderEdgesOfVertex[1]] + positions[borderEdgesOfVertex[2]]) / 2.0
				)
			)
		)
		if not isSolvable do return -1

		-- Valence 3 has no local inverse: use E = (S + otherOriginal + F1 + F2) / 4 from solved neighbours.
		local
		unsolvedVertices = for vertexIndex in originalVertices where solvedPositions[vertexIndex] == undefined collect vertexIndex,
		madeProgress = true

		while unsolvedVertices.count > 0 and madeProgress do
		(
			madeProgress = false
			local stillUnsolved = #()
			for originalVertex in unsolvedVertices do
			(
				local
				estimateSum = [0, 0, 0],
				estimateCount = 0

				for edgeVertex in edgeNeighbours[originalVertex] do
				(
					local otherOriginal = edgeOriginals[edgeVertex][1]
					if otherOriginal == originalVertex do otherOriginal = edgeOriginals[edgeVertex][2]
					if solvedPositions[otherOriginal] != undefined do
					(
						estimateSum += 4 * positions[edgeVertex] - solvedPositions[otherOriginal] - positions[edgeFacePoints[edgeVertex][1]] - positions[edgeFacePoints[edgeVertex][2]]
						estimateCount += 1
					)
				)
				if estimateCount > 0 then
				(
					solvedPositions[originalVertex] = estimateSum / estimateCount
					madeProgress = true
				)
				else
				(
					append stillUnsolved originalVertex
				)
			)
			unsolvedVertices = stillUnsolved
		)
		if unsolvedVertices.count > 0 do return -1

		-- Check: subdivide the solved cage again and compare with the input.
		local predictedFacePoints = #()
		for facePoint in faceVertices do
		(
			local
			cornerSum = [0, 0, 0],
			touchingFaces = vertexFaces[facePoint]

			for faceIndex in touchingFaces do
			(
				local
				quadVertices = faces[faceIndex],
				cornerIndex = findItem quadVertices facePoint

				cornerSum += solvedPositions[quadVertices[cornerAt cornerIndex 2]]
			)
			predictedFacePoints[facePoint] = cornerSum / touchingFaces.count
			maxError = amax maxError (distance predictedFacePoints[facePoint] positions[facePoint])
		)
		for edgeVertex in edgeVertices do
		(
			local predictedEdge = undefined
			if borderEdgePoints[edgeVertex] then
			(
				predictedEdge = (solvedPositions[edgeOriginals[edgeVertex][1]] + solvedPositions[edgeOriginals[edgeVertex][2]]) / 2.0
			)
			else
			(
				predictedEdge = (solvedPositions[edgeOriginals[edgeVertex][1]] + solvedPositions[edgeOriginals[edgeVertex][2]] \
					+ predictedFacePoints[edgeFacePoints[edgeVertex][1]] + predictedFacePoints[edgeFacePoints[edgeVertex][2]]) / 4.0
			)
			maxError = amax maxError (distance predictedEdge positions[edgeVertex])
		)
		for originalVertex in borderOriginals do
		(
			local predictedOriginal = solvedPositions[originalVertex]
			if vertexFaces[originalVertex].count > 1 do
			(
				local neighbourSum = [0, 0, 0]
				for edgeVertex in borderEdges[originalVertex] do
				(
					local otherOriginal = edgeOriginals[edgeVertex][1]
					if otherOriginal == originalVertex do otherOriginal = edgeOriginals[edgeVertex][2]
					neighbourSum += solvedPositions[otherOriginal]
				)
				predictedOriginal = (neighbourSum + 6 * solvedPositions[originalVertex]) / 8.0
			)
			maxError = amax maxError (distance predictedOriginal positions[originalVertex])
		)
		for originalVertex in originalVertices where not borderOriginals[originalVertex] do
		(
			local
			touchingFaces = vertexFaces[originalVertex],
			valence = touchingFaces.count,
			neighbourSum = [0, 0, 0],
			faceSum = [0, 0, 0]

			for faceIndex in touchingFaces do
			(
				local
				quadVertices = faces[faceIndex],
				cornerIndex = findItem quadVertices originalVertex

				faceSum += predictedFacePoints[quadVertices[cornerAt cornerIndex 2]]
			)
			for edgeVertex in edgeNeighbours[originalVertex] do
			(
				local otherOriginal = edgeOriginals[edgeVertex][1]
				if otherOriginal == originalVertex do otherOriginal = edgeOriginals[edgeVertex][2]
				neighbourSum += solvedPositions[otherOriginal]
			)
			local predictedOriginal = ((valence - 2) * solvedPositions[originalVertex] + (faceSum + neighbourSum) / valence) / valence
			maxError = amax maxError (distance predictedOriginal positions[originalVertex])
		)
		maxError
	)

	-- TurboSmooth smooths map channels too: inside a UV island with the same rule as positions,
	-- while vertices on a seam stay where they are. Returns the solved value per dense map vertex
	-- (only those at original-vertex corners are filled).
	-- fixedVertices: border vertices whose UV TurboSmooth leaves alone at this level (see unSubdivideNode).
	function solveMapChannel meshData vertexFaces labels channelIndex fixedVertices =
	(
		local
		faces = meshData[#faces],
		channelVerts = meshData[#mapVerts][channelIndex],
		channelFaces = meshData[#mapFaces][channelIndex],
		solvedValues = #(),
		valenceThreeCorners = #()	-- #(originalVertex, mapVertex) waiting for solved neighbours

		solvedValues[channelVerts.count] = undefined
		for originalVertex = 1 to meshData[#positions].count where labels[originalVertex] == LABEL_ORIGINAL do
		(
			local
			touchingFaces = vertexFaces[originalVertex],
			valence = touchingFaces.count,
			cornerMapVertices = #(),
			edgeMapVertices = #(),		-- per geometric edge point: the map vertices seen at it
			edgeGeometricVertices = #(),
			edgeFacePointSums = #(),	-- per geometric edge point: the face points of the quads that touch it
			faceSum = [0, 0, 0]

			for faceIndex in touchingFaces do
			(
				local
				quadVertices = faces[faceIndex],
				cornerIndex = findItem quadVertices originalVertex,
				mapFace = channelFaces[faceIndex],
				facePointValue = channelVerts[mapFace[cornerAt cornerIndex 2]]

				appendIfUnique cornerMapVertices mapFace[cornerIndex]
				faceSum += facePointValue
				for step in #(1, 3) do
				(
					local
					edgeVertex = quadVertices[cornerAt cornerIndex step],
					edgeSlot = findItem edgeGeometricVertices edgeVertex

					if edgeSlot == 0 do
					(
						append edgeGeometricVertices edgeVertex
						append edgeMapVertices #()
						append edgeFacePointSums [0, 0, 0]
						edgeSlot = edgeGeometricVertices.count
					)
					appendIfUnique edgeMapVertices[edgeSlot] mapFace[cornerAt cornerIndex step]
					edgeFacePointSums[edgeSlot] += facePointValue
				)
			)

			-- A vertex is on a seam when it has more than one UV of its own. A vertex with a single UV can
			-- still touch a seam edge (the seam ends at a neighbour, like a sphere pole): TurboSmooth then
			-- averages that neighbour's UVs from the two sides of the edge, and the edge point on the seam
			-- is a plain midpoint of the vertex and the neighbour on that side.
			local isOnSeam = cornerMapVertices.count > 1
			local hasSeamEdge = false
			for seenMapVertices in edgeMapVertices where seenMapVertices.count > 1 do hasSeamEdge = true

			if isOnSeam then
			(
				for mapVertex in cornerMapVertices do solvedValues[mapVertex] = channelVerts[mapVertex]
			)
			else if edgeGeometricVertices.count > valence then
			(
				-- Mesh border: same rule as the positions. A corner (one quad) stays; otherwise S = 2V' - (E1 + E2) / 2.
				local cornerValue = channelVerts[cornerMapVertices[1]]
				if valence == 1 or fixedVertices[originalVertex] then
				(
					solvedValues[cornerMapVertices[1]] = cornerValue
				)
				else
				(
					local borderEdgeSum = [0, 0, 0]
					for slot = 1 to edgeGeometricVertices.count where vertexFaces[edgeGeometricVertices[slot]].count == 2 do
					(
						borderEdgeSum += channelVerts[edgeMapVertices[slot][1]]
					)
					solvedValues[cornerMapVertices[1]] = 2 * cornerValue - borderEdgeSum / 2.0
				)
			)
			else if hasSeamEdge and valence != 3 then
			(
				-- n^2 V' = n (n - 2) S + sumF + sumNeighbours, with each neighbour 4E - S - F1 - F2 across a normal edge
				-- and Ea + Eb - S across a seam edge (the two sides averaged).
				local edgeTerm = [0, 0, 0]
				for slot = 1 to edgeGeometricVertices.count do
				(
					if edgeMapVertices[slot].count > 1 then
					(
						for seenMapVertex in edgeMapVertices[slot] do edgeTerm += channelVerts[seenMapVertex]
					)
					else
					(
						edgeTerm += 4 * channelVerts[edgeMapVertices[slot][1]] - edgeFacePointSums[slot]
					)
				)
				solvedValues[cornerMapVertices[1]] = (valence * valence * channelVerts[cornerMapVertices[1]] - faceSum - edgeTerm) / (valence * (valence - 3))
			)
			else if valence == 3 then
			(
				append valenceThreeCorners #(originalVertex, cornerMapVertices[1])
			)
			else
			(
				local edgeSum = [0, 0, 0]
				for seenMapVertices in edgeMapVertices do edgeSum += channelVerts[seenMapVertices[1]]
				solvedValues[cornerMapVertices[1]] = (valence * channelVerts[cornerMapVertices[1]] - (4 * edgeSum - faceSum) / valence) / (valence - 3)
			)
		)

		-- Valence 3 inside an island: E = (S + other + F1 + F2) / 4 along any edge whose other end is solved.
		local madeProgress = true
		while valenceThreeCorners.count > 0 and madeProgress do
		(
			madeProgress = false
			local stillUnsolved = #()
			for pendingCorner in valenceThreeCorners do
			(
				local
				originalVertex = pendingCorner[1],
				mapVertex = pendingCorner[2],
				estimateSum = [0, 0, 0],
				estimateCount = 0

				for faceIndex in vertexFaces[originalVertex] do
				(
					local
					quadVertices = faces[faceIndex],
					cornerIndex = findItem quadVertices originalVertex,
					edgeVertex = quadVertices[cornerAt cornerIndex 1],
					edgeMapVertex = channelFaces[faceIndex][cornerAt cornerIndex 1],
					otherOriginalMap = undefined,
					facePointSum = [0, 0, 0]

					for edgeFace in vertexFaces[edgeVertex] do
					(
						local
						edgeQuad = faces[edgeFace],
						edgeCorner = findItem edgeQuad edgeVertex

						for step in #(1, 3) do
						(
							local neighbourVertex = edgeQuad[cornerAt edgeCorner step]
							if labels[neighbourVertex] == LABEL_FACE then
							(
								facePointSum += channelVerts[channelFaces[edgeFace][cornerAt edgeCorner step]]
							)
							else if neighbourVertex != originalVertex do
							(
								otherOriginalMap = channelFaces[edgeFace][cornerAt edgeCorner step]
							)
						)
					)
					-- Each face point is seen from two of the edge point's four quads.
					if otherOriginalMap != undefined and solvedValues[otherOriginalMap] != undefined do
					(
						estimateSum += 4 * channelVerts[edgeMapVertex] - solvedValues[otherOriginalMap] - facePointSum / 2.0
						estimateCount += 1
					)
				)
				if estimateCount > 0 then
				(
					solvedValues[mapVertex] = estimateSum / estimateCount
					madeProgress = true
				)
				else
				(
					append stillUnsolved pendingCorner
				)
			)
			valenceThreeCorners = stillUnsolved
		)
		for pendingCorner in valenceThreeCorners do solvedValues[pendingCorner[2]] = channelVerts[pendingCorner[2]]
		solvedValues
	)

	-- Builds the coarse mesh data: one polygon per face point, corners are the original vertices.
	function buildCoarseData meshData vertexFaces labels solvedPositions fixedVertices =
	(
		local
		faces = meshData[#faces],
		coarseData = makeMeshData(),
		newVertexIndex = #(),
		channelCount = meshData[#mapChannels].count,
		newMapIndex = for i = 1 to channelCount collect #(),
		solvedMapValues = for channelIndex = 1 to channelCount collect solveMapChannel meshData vertexFaces labels channelIndex fixedVertices

		for vertexIndex = 1 to meshData[#positions].count where labels[vertexIndex] == LABEL_ORIGINAL do
		(
			append coarseData[#positions] solvedPositions[vertexIndex]
			append coarseData[#sourceVertex] vertexIndex
			newVertexIndex[vertexIndex] = coarseData[#positions].count
		)
		coarseData[#mapChannels] = deepCopy meshData[#mapChannels]
		coarseData[#mapVerts] = for i = 1 to channelCount collect #()
		coarseData[#mapFaces] = for i = 1 to channelCount collect #()

		for facePoint = 1 to meshData[#positions].count where labels[facePoint] == LABEL_FACE do
		(
			-- Each quad around the face point reads (F, x, V, y); the next quad's x is this quad's y.
			local
			touchingFaces = vertexFaces[facePoint],
			quadCorners = for faceIndex in touchingFaces collect findItem faces[faceIndex] facePoint,
			orderedQuads = #(1),
			isChainBroken = false

			while orderedQuads.count < touchingFaces.count and not isChainBroken do
			(
				local
				lastQuad = orderedQuads[orderedQuads.count],
				lastFace = faces[touchingFaces[lastQuad]],
				exitEdge = lastFace[cornerAt quadCorners[lastQuad] 3],
				nextQuad = 0

				for q = 1 to touchingFaces.count where nextQuad == 0 do
				(
					if faces[touchingFaces[q]][cornerAt quadCorners[q] 1] == exitEdge do nextQuad = q
				)
				if nextQuad == 0 or findItem orderedQuads nextQuad > 0 then isChainBroken = true
				else append orderedQuads nextQuad
			)
			if isChainBroken do return undefined

			local
			coarseFace = #(),
			firstFace = touchingFaces[orderedQuads[1]]

			for q in orderedQuads do
			(
				append coarseFace newVertexIndex[faces[touchingFaces[q]][cornerAt quadCorners[q] 2]]
			)
			append coarseData[#faces] coarseFace
			append coarseData[#matIds] meshData[#matIds][firstFace]
			append coarseData[#smoothGroups] meshData[#smoothGroups][firstFace]

			for channelIndex = 1 to channelCount do
			(
				local coarseMapFace = #()
				for q in orderedQuads do
				(
					local
						denseFace = touchingFaces[q],
						denseMapVertex = meshData[#mapFaces][channelIndex][denseFace][cornerAt quadCorners[q] 2]

					if newMapIndex[channelIndex][denseMapVertex] == undefined do
					(
						append coarseData[#mapVerts][channelIndex] solvedMapValues[channelIndex][denseMapVertex]
						newMapIndex[channelIndex][denseMapVertex] = coarseData[#mapVerts][channelIndex].count
					)
					append coarseMapFace newMapIndex[channelIndex][denseMapVertex]
				)
				append coarseData[#mapFaces][channelIndex] coarseMapFace
			)
		)
		coarseData
	)

	-- One level down. Returns the coarse mesh data, or undefined (reason in lastReport).
	function unsubdivideOnce meshData tolerance:DEFAULT_TOLERANCE fixedVertices:#{} =
	(
		local
		faces = meshData[#faces],
		positions = meshData[#positions],
		vertexFaces = buildVertexFaces meshData,
		components = findComponents meshData vertexFaces,
		labels = for i = 1 to positions.count collect LABEL_UNKNOWN,
		solvedPositions = #(),
		boundsMin = positions[1],
		boundsMax = positions[1],
		worstError = 0.0

		for vertexPosition in positions do
		(
			boundsMin = [amin boundsMin.x vertexPosition.x, amin boundsMin.y vertexPosition.y, amin boundsMin.z vertexPosition.z]
			boundsMax = [amax boundsMax.x vertexPosition.x, amax boundsMax.y vertexPosition.y, amax boundsMax.z vertexPosition.z]
		)
		local allowedError = tolerance * (distance boundsMin boundsMax)

		for componentIndex = 1 to components.count do
		(
			local
			componentFaces = components[componentIndex],
			componentVertices = #(),
			bestError = -1,
			bestLabels = undefined,
			bestPositions = undefined

			for faceIndex in componentFaces do
			(
				for vertexIndex in faces[faceIndex] do appendIfUnique componentVertices vertexIndex
			)

			-- The seed quad's original vertex is one of its 4 corners: try each, keep the best fit.
			for seedCorner = 1 to 4 do
			(
				if labelComponent meshData vertexFaces componentFaces componentFaces[1] seedCorner labels do
				(
					local trialPositions = #()
					trialPositions[positions.count] = undefined
					local trialError = solveComponent meshData vertexFaces componentVertices labels trialPositions
					if trialError >= 0 and (bestError < 0 or trialError < bestError) do
					(
						bestError = trialError
						bestLabels = for vertexIndex in componentVertices collect labels[vertexIndex]
						bestPositions = for vertexIndex in componentVertices collect trialPositions[vertexIndex]
					)
				)
			)

			if bestError < 0 or bestError > allowedError do
			(
				lastReport = "Piece " + componentIndex as string + " of " + components.count as string \
					+ " is not a TurboSmooth result (best error " + bestError as string + ", allowed " + allowedError as string + ")."
				return undefined
			)
			for i = 1 to componentVertices.count do
			(
				labels[componentVertices[i]] = bestLabels[i]
				solvedPositions[componentVertices[i]] = bestPositions[i]
			)
			worstError = amax worstError bestError
		)

		lastLabels = labels
		local coarseData = buildCoarseData meshData vertexFaces labels solvedPositions fixedVertices
		if coarseData == undefined then
		(
			lastReport = "Could not order the quads around a face point."
		)
		else
		(
			lastReport = "Level: " + positions.count as string + " -> " + coarseData[#positions].count as string \
				+ " verts (error " + worstError as string + ")"
		)
		coarseData
	)

	function buildNode meshData sourceNode =
	(
		local
		triangleFaces = #(),
		triangleEdgeVisibility = #(),
		trianglePolygon = #(),
		polygons = meshData[#faces],
		newNode = undefined,
		highestChannel = 1

		for polygonIndex = 1 to polygons.count do
		(
			local
			polygonVertices = polygons[polygonIndex],
			cornerCount = polygonVertices.count

			for t = 2 to cornerCount - 1 do
			(
				append triangleFaces [polygonVertices[1], polygonVertices[t], polygonVertices[t + 1]]
				append triangleEdgeVisibility #(t == 2, true, t == cornerCount - 1)
				append trianglePolygon #(polygonIndex, t)
			)
		)

		newNode = mesh vertices:meshData[#positions] faces:triangleFaces
		newNode.name = sourceNode.name + "_UnSmoothed"

		for triangleIndex = 1 to triangleFaces.count do
		(
			local polygonIndex = trianglePolygon[triangleIndex][1]
			for edgeIndex = 1 to 3 do setEdgeVis newNode triangleIndex edgeIndex triangleEdgeVisibility[triangleIndex][edgeIndex]
			setFaceMatID newNode triangleIndex meshData[#matIds][polygonIndex]
			setFaceSmoothGroup newNode triangleIndex meshData[#smoothGroups][polygonIndex]
		)

		for channel in meshData[#mapChannels] do highestChannel = amax highestChannel channel
		meshop.setNumMaps newNode (highestChannel + 1) keep:true

		for channelIndex = 1 to meshData[#mapChannels].count do
		(
			local
			channel = meshData[#mapChannels][channelIndex],
			channelVerts = meshData[#mapVerts][channelIndex]

			meshop.setMapSupport newNode channel true
			meshop.setNumMapVerts newNode channel channelVerts.count
			for i = 1 to channelVerts.count do meshop.setMapVert newNode channel i channelVerts[i]
			for triangleIndex = 1 to triangleFaces.count do
			(
				local
					polygonIndex = trianglePolygon[triangleIndex][1],
					t = trianglePolygon[triangleIndex][2],
					polygonMapFace = meshData[#mapFaces][channelIndex][polygonIndex]

				meshop.setMapFace newNode channel triangleIndex [polygonMapFace[1], polygonMapFace[t], polygonMapFace[t + 1]]
			)
		)
		update newNode
		convertToPoly newNode
		for channel = -2 to (polyop.getNumMaps newNode) - 1 do
		(
			if findItem meshData[#mapChannels] channel == 0 and polyop.getMapSupport newNode channel do polyop.setMapSupport newNode channel false
		)

		newNode.transform = sourceNode.transform
		newNode.objectOffsetPos = sourceNode.objectOffsetPos
		newNode.objectOffsetRot = sourceNode.objectOffsetRot
		newNode.objectOffsetScale = sourceNode.objectOffsetScale
		newNode.parent = sourceNode.parent
		newNode.material = sourceNode.material
		newNode.wirecolor = sourceNode.wirecolor
		sourceNode.layer.addNode newNode
		newNode
	)

	-- A node the tool can work on: an Editable Poly with no modifiers.
	function isCandidateNode candidateNode =
	(
		isValidNode candidateNode and classOf candidateNode.baseObject == Editable_Poly and candidateNode.modifiers.count == 0
	)

	-- Removes up to levelCount TurboSmooth iterations from sourceNode (0 = as many as possible).
	-- makeCopy true: returns a new node "<name>_UnSmoothed" and leaves the source alone.
	-- makeCopy false: replaces the source's geometry and returns the source.
	-- Returns undefined when nothing could be removed. The report is left in lastReport.
	function unSubdivideNode sourceNode levelCount makeCopy tolerance:DEFAULT_TOLERANCE =
	(
		local
		reportLines = #(),
		levelsRemoved = 0,
		currentData = undefined,
		newNode = undefined,
		resultNode = undefined

		if not isCandidateNode sourceNode then
		(
			lastReport = "Needs an Editable Poly node with no modifiers."
			return undefined
		)
		if not makeCopy and (refs.dependentNodes sourceNode.baseObject).count > 1 do
		(
			lastReport = "The object is instanced; turn on Work on a copy."
			return undefined
		)

		-- 0 means as many levels as the mesh allows
		local levelLimit = levelCount
		if levelCount == 0 do levelLimit = ALL_LEVELS_LIMIT

		-- Pass 1: peel the levels and remember how each level's vertices were labelled.
		local
			levelLabels = #(),		-- per level: the labels of that level's finer mesh
			levelSources = #()		-- per level: for each coarse vertex, its vertex in the finer mesh

		currentData = readPoly sourceNode
		while levelsRemoved < levelLimit do
		(
			local coarseData = unsubdivideOnce currentData tolerance:tolerance
			append reportLines lastReport
			if coarseData == undefined then exit
			append levelLabels lastLabels
			append levelSources coarseData[#sourceVertex]
			currentData = coarseData
			levelsRemoved += 1
		)

		-- Pass 2, only when it matters. Positions follow the same rules at every level, but when
		-- TurboSmooth runs several iterations in one go, a border vertex that was created as an edge
		-- point in an earlier iteration keeps its UV in the later ones. Peeling again with those
		-- vertices marked fixed gives the UVs back exactly.
		if levelsRemoved > 1 and currentData[#mapChannels].count > 0 and (polyop.getOpenEdges sourceNode.baseObject).numberSet > 0 do
		(
			local
			secondData = readPoly sourceNode,
			isBornEarlier = for levelIndex = 1 to levelsRemoved collect #{}	-- per level: its coarse vertices that were edge points of any later (coarser) level

			-- Work from the coarsest level up: a vertex is "born" if it is an edge point of the next level,
			-- or if it is the same vertex as one that is born further down.
			for levelIndex = levelsRemoved - 1 to 1 by -1 do
			(
				for coarseVertex = 1 to levelLabels[levelIndex + 1].count where levelLabels[levelIndex + 1][coarseVertex] == LABEL_EDGE do
				(
					isBornEarlier[levelIndex][coarseVertex] = true
				)
				for nextVertex in isBornEarlier[levelIndex + 1] do
				(
					isBornEarlier[levelIndex][levelSources[levelIndex + 1][nextVertex]] = true
				)
			)

			for levelIndex = 1 to levelsRemoved while secondData != undefined do
			(
				local fixedVertices = #{}
				for coarseVertex in isBornEarlier[levelIndex] do fixedVertices[levelSources[levelIndex][coarseVertex]] = true
				secondData = unsubdivideOnce secondData tolerance:tolerance fixedVertices:fixedVertices
			)
			if secondData != undefined do currentData = secondData
		)

		if levelsRemoved > 0 do
		(
			undo "Un-TurboSmooth" on
			(
				newNode = buildNode currentData sourceNode
				if makeCopy then
				(
					resultNode = newNode
				)
				else
				(
					replaceInstances sourceNode.baseObject newNode.baseObject
					delete newNode
					resultNode = sourceNode
				)
			)
		)
		if levelCount == 0 then append reportLines ("Levels removed: " + levelsRemoved as string)
		else append reportLines ("Levels removed: " + levelsRemoved as string + " of " + levelCount as string)
		lastReport = ""
		for reportLine in reportLines do lastReport += reportLine + "\r\n"
		format "MT_UnTurbosmooth:\n%" lastReport
		resultNode
	)

	local sourceNode = undefined

	group "Object Select"
	(
		pickButton pickNodeButton "Select Object" width:120 filter:isCandidateNode autoDisplay:false tooltip:"Object must be a collapsed editable poly"
		checkbox makeCopyCheckbox "Work on a copy" checked:true tooltip:"Keep the original object intact" offset:[20,0]
	)
	
	spinner levelSpinner "Levels to reverse: " range:[0, MAX_LEVELS, 0] type:#integer fieldWidth:40 tooltip:"Set to 0 to reverse as many levels as possible"
	label levelsLabel "0 = reverses all levels"
	button runButton "Un-TurboSmooth" width:160 height:28 enabled:false
	
	function setSourceNode newSourceNode =
	(
		sourceNode = newSourceNode
		if isValidNode sourceNode then
		(
			pickNodeButton.text = sourceNode.name
			runButton.enabled = true
		)
		else
		(
			pickNodeButton.text = "Select Object"
			runButton.enabled = false
		)
	)

	on pickNodeButton picked pickedNode do setSourceNode pickedNode

	on runButton pressed do
	(
		local resultNode = unSubdivideNode sourceNode levelSpinner.value makeCopyCheckbox.checked
		if isValidNode resultNode do select resultNode
		setSourceNode sourceNode
		if resultNode == undefined do
		(
			messageBox "UnTurboSmooth failed. Check the listener for details."
		)
	)
	
)
AddSubRollout MakeToolbox.theSubrollout UnTurbosmoothToolModule