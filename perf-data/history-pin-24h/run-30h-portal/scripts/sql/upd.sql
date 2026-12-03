\set k random(1, 1000000)
UPDATE hot SET v = v + 1, pad = md5(random()::text) WHERE k = :k;
