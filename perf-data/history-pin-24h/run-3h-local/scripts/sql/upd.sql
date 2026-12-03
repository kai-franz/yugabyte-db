\set k random(1, 20000)
UPDATE hot SET v = v + 1 WHERE k = :k;
