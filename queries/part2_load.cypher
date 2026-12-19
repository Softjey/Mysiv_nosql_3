// Run order: constraints -> users -> movies/genres -> ratings (see README).
// Usage: docker exec -i neo4j_movielens cypher-shell -u neo4j -p password123 < queries/part2_load.cypher

// ---------------------------------------------------------------
// 0. Constraints (each one also creates a unique index) - before any loading
// ---------------------------------------------------------------
CREATE CONSTRAINT user_id IF NOT EXISTS FOR (u:User) REQUIRE u.userId IS UNIQUE;
CREATE CONSTRAINT movie_id IF NOT EXISTS FOR (m:Movie) REQUIRE m.movieId IS UNIQUE;
CREATE CONSTRAINT genre_name IF NOT EXISTS FOR (g:Genre) REQUIRE g.name IS UNIQUE;

// ---------------------------------------------------------------
// 1. Users
// ---------------------------------------------------------------
LOAD CSV WITH HEADERS FROM 'file:///users.csv' AS row
MERGE (u:User {userId: toInteger(row.userId)})
SET u.gender = row.gender,
    u.age = toInteger(row.age),
    u.occupation = toInteger(row.occupation);

// ---------------------------------------------------------------
// 2. Movies (year is parsed out of the "Title (1995)" suffix)
// ---------------------------------------------------------------
LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MERGE (m:Movie {movieId: toInteger(row.movieId)})
SET m.title = trim(substring(row.title, 0, size(row.title) - 6)),
    m.year = toInteger(substring(right(row.title, 5), 0, 4));

// ---------------------------------------------------------------
// 3. Genres + HAS_GENRE edges
// ---------------------------------------------------------------
LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MATCH (m:Movie {movieId: toInteger(row.movieId)})
UNWIND split(row.genres, '|') AS genreName
MERGE (g:Genre {name: genreName})
MERGE (m)-[:HAS_GENRE]->(g);

// ---------------------------------------------------------------
// 4. Extra index on movie title (edges are loaded next, constraints above already index the ids)
// ---------------------------------------------------------------
CREATE INDEX movie_title IF NOT EXISTS FOR (m:Movie) ON (m.title);

// ---------------------------------------------------------------
// 5. Ratings in batches of 10 000 rows, one transaction per batch
// ---------------------------------------------------------------
CALL apoc.periodic.iterate(
  "LOAD CSV WITH HEADERS FROM 'file:///ratings.csv' AS row RETURN row",
  "MATCH (u:User {userId: toInteger(row.userId)})
   MATCH (m:Movie {movieId: toInteger(row.movieId)})
   MERGE (u)-[r:RATED]->(m)
   SET r.rating = toInteger(row.rating), r.timestamp = toInteger(row.timestamp)",
  {batchSize: 10000, parallel: false}
)
YIELD batches, total, errorMessages
RETURN batches, total, errorMessages;

// ---------------------------------------------------------------
// 6. Sanity check
// ---------------------------------------------------------------
MATCH (u:User) RETURN count(u) AS users;
MATCH (m:Movie) RETURN count(m) AS movies;
MATCH (g:Genre) RETURN count(g) AS genres;
MATCH ()-[r:RATED]->() RETURN count(r) AS ratings;
MATCH ()-[r:HAS_GENRE]->() RETURN count(r) AS movie_genre_edges;
