CREATE TABLE hot (k int PRIMARY KEY, v bigint NOT NULL);
INSERT INTO hot SELECT g, 0 FROM generate_series(1, 20000) g;
CREATE SEQUENCE qs CACHE 1000;
CREATE TABLE queue (id bigint, payload text, PRIMARY KEY (id ASC));
