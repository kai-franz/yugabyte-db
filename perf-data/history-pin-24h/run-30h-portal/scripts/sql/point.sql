\set k random(1, 1000000)
SELECT v FROM hot WHERE k = :k;
