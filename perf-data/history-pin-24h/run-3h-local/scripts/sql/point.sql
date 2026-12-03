\set k random(1, 20000)
SELECT v FROM hot WHERE k = :k;
