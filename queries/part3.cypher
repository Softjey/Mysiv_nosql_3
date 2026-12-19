// Usage: docker exec -i neo4j_movielens cypher-shell -u neo4j -p password123 < queries/part3.cypher

// ---------------------------------------------------------------
// Query 1. Thriller movies with average rating above 4.0
// ---------------------------------------------------------------
MATCH (m:Movie)-[:HAS_GENRE]->(:Genre {name: 'Thriller'})
MATCH (m)<-[r:RATED]-(:User)
WITH m, avg(r.rating) AS avg_rating, count(r) AS ratings_count
WHERE avg_rating > 4.0
RETURN m.title AS title, m.year AS year, round(avg_rating, 2) AS avg_rating, ratings_count
ORDER BY avg_rating DESC, ratings_count DESC;

// ---------------------------------------------------------------
// Query 2. Users who gave a rating of 5 to more than 50 movies
// ---------------------------------------------------------------
MATCH (u:User)-[r:RATED {rating: 5}]->(:Movie)
WITH u, count(r) AS five_star_count
WHERE five_star_count > 50
RETURN u.userId AS userId, u.gender AS gender, u.age AS age, five_star_count
ORDER BY five_star_count DESC
LIMIT 20;

// ---------------------------------------------------------------
// Query 3. Movies that both user 1 and user 2 rated >= 4
// ---------------------------------------------------------------
MATCH (u1:User {userId: 1})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User {userId: 2})
WHERE r1.rating >= 4 AND r2.rating >= 4
RETURN m.title AS title, r1.rating AS user1_rating, r2.rating AS user2_rating
ORDER BY title;

// ---------------------------------------------------------------
// Query 4. Genres: average rating and number of ratings
// ---------------------------------------------------------------
MATCH (g:Genre)<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WITH g, avg(r.rating) AS avg_rating, count(r) AS ratings_count, count(DISTINCT m) AS movies_count
RETURN g.name AS genre, round(avg_rating, 3) AS avg_rating, ratings_count, movies_count
ORDER BY avg_rating DESC;

// ---------------------------------------------------------------
// Query 5. "Users with similar taste also liked" for user 1
//   1) find the 50 users who liked (>= 4) the most of the same movies as user 1
//   2) take movies those users liked that user 1 has not rated yet
//   3) rank by how many neighbours liked it, weighted by neighbour similarity
// ---------------------------------------------------------------
MATCH (me:User {userId: 1})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(peer:User)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND peer <> me
WITH me, peer, count(m) AS shared_liked
ORDER BY shared_liked DESC
LIMIT 50
MATCH (peer)-[r:RATED]->(rec:Movie)
WHERE r.rating >= 4 AND NOT (me)-[:RATED]->(rec)
WITH rec, count(DISTINCT peer) AS peers_who_liked, sum(shared_liked) AS score, avg(r.rating) AS peers_avg_rating
WHERE peers_who_liked >= 5
RETURN rec.title AS title, rec.year AS year, peers_who_liked, round(peers_avg_rating, 2) AS peers_avg_rating, score
ORDER BY score DESC, peers_avg_rating DESC
LIMIT 10;

// ---------------------------------------------------------------
// Query 6. Shortest chain between two users through shared movies
// ---------------------------------------------------------------
// 6a. Users 1 and 2 (they rated common movies, so the chain is short)
MATCH p = shortestPath((a:User {userId: 1})-[:RATED*..10]-(b:User {userId: 2}))
RETURN length(p) AS path_length,
       [n IN nodes(p) | CASE WHEN n:User THEN 'User ' + toString(n.userId) ELSE n.title END] AS chain;

// 6b. A pair of users that share no rated movie at all (chain has to go through a third user)
MATCH (a:User {userId: 98}), (b:User {userId: 665})
WHERE NOT EXISTS { (a)-[:RATED]->(:Movie)<-[:RATED]-(b) }
MATCH p = shortestPath((a)-[:RATED*..10]-(b))
RETURN length(p) AS path_length,
       [n IN nodes(p) | CASE WHEN n:User THEN 'User ' + toString(n.userId) ELSE n.title END] AS chain;
