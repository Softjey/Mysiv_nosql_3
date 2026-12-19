// Usage: docker exec -i neo4j_movielens cypher-shell -u neo4j -p password123 < queries/part4_supernodes.cypher

// ---------------------------------------------------------------
// Step 1a. Top-10 nodes by degree for every label
// ---------------------------------------------------------------
MATCH (u:User)
WITH u, COUNT { (u)--() } AS degree
ORDER BY degree DESC
LIMIT 10
RETURN 'User' AS label, u.userId AS node, degree;

MATCH (m:Movie)
WITH m, COUNT { (m)--() } AS degree
ORDER BY degree DESC
LIMIT 10
RETURN 'Movie' AS label, m.title AS node, degree;

MATCH (g:Genre)
WITH g, COUNT { (g)--() } AS degree
ORDER BY degree DESC
RETURN 'Genre' AS label, g.name AS node, degree;

// ---------------------------------------------------------------
// Step 1b. Degree distribution per label: how far is the head from the typical node?
// ---------------------------------------------------------------
MATCH (u:User)
WITH COUNT { (u)--() } AS degree
RETURN 'User' AS label, count(*) AS nodes, min(degree) AS min_degree,
       percentileCont(degree, 0.5) AS median, percentileCont(degree, 0.99) AS p99, max(degree) AS max_degree;

MATCH (m:Movie)
WITH COUNT { (m)--() } AS degree
RETURN 'Movie' AS label, count(*) AS nodes, min(degree) AS min_degree,
       percentileCont(degree, 0.5) AS median, percentileCont(degree, 0.99) AS p99, max(degree) AS max_degree;

MATCH (g:Genre)
WITH COUNT { (g)--() } AS degree
RETURN 'Genre' AS label, count(*) AS nodes, min(degree) AS min_degree,
       percentileCont(degree, 0.5) AS median, percentileCont(degree, 0.99) AS p99, max(degree) AS max_degree;

// ---------------------------------------------------------------
// Step 2. Cost of touching a super node: same shape of query for a genre and for a regular movie
// (PROFILE shows db hits and rows)
// ---------------------------------------------------------------
PROFILE MATCH (g:Genre {name: 'Drama'})<-[:HAS_GENRE]-(m:Movie) RETURN count(m);
PROFILE MATCH (m:Movie {title: 'Spiral Staircase, The'})<-[:RATED]-(u:User) RETURN count(u);
PROFILE MATCH (m:Movie {title: 'American Beauty'})<-[:RATED]-(u:User) RETURN count(u);

// ---------------------------------------------------------------
// Step 3. Mitigation: a genre-level statistics cache so queries do not walk the whole genre
// ---------------------------------------------------------------
MATCH (g:Genre)<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WITH g, count(DISTINCT m) AS movies_count, count(r) AS ratings_count, avg(r.rating) AS avg_rating
SET g.movies_count = movies_count, g.ratings_count = ratings_count, g.avg_rating = round(avg_rating, 3)
RETURN g.name AS genre, g.movies_count, g.ratings_count, g.avg_rating
ORDER BY ratings_count DESC;
