\set h random(0, 64880)
SELECT count(*), sum(v) FROM hot WHERE yb_hash_code(k) >= :h AND yb_hash_code(k) < :h + 655;
