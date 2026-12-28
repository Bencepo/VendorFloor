-- What a full scan hands to "Everything else" of Buy > Groups (GroupScan.lua X.Flip): the plan as a find.
return function(ns, finish)
	local kept, found = ns.Groups, nil
	ns.Groups = { Scan = { Item = function() end, Done = function() end, Flip = function(it, plan, days)
		found = { mode = "flips", id = it.id, key = it.key, pk = ns.DealKey(it.key), count = plan.units, price = nil, vendor = plan.net,
			flipMax = plan.maxUnit, flipNext = plan.next, flipResale = plan.resale, flipCap = plan.cap, flipUnits = plan.units,
			flipPerDay = plan.perDay, flipVolumeSource = plan.volumeSource, flipQty = plan.qty, days = days,
			profit = plan.net * plan.units - plan.cost }
		for _, x in ipairs(it.a) do if not x[3] then found.price = math.min(found.price or x[1], x[1]) end end
	end } }
	finish()
	ns.Groups = kept
	return found
end
