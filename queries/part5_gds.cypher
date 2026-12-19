// Optional part. Usage: docker exec -i neo4j_movielens cypher-shell -u neo4j -p password123 < queries/part5_gds.cypher
// Temporary CO_RATED / SIMILAR edges and the u.community property are removed at the end of each block.

// ===============================================================
// 5.1 PageRank on the movie graph (movies linked by users who liked both)
// ===============================================================
MATCH (m1:Movie)<-[r1:RATED]-(u:User)-[r2:RATED]->(m2:Movie)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND id(m1) < id(m2)
WITH m1, m2, count(u) AS weight
WHERE size([(m1)<-[:RATED]-() | 1]) > 20
  AND size([(m2)<-[:RATED]-() | 1]) > 20
WITH m1, m2, weight
ORDER BY weight DESC
LIMIT 50000
MERGE (m1)-[co:CO_RATED]-(m2)
SET co.weight = weight;

CALL gds.graph.project(
  'movieGraph',
  'Movie',
  { CO_RATED: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount;

// Step 3a. Convergence and score distribution
CALL gds.pageRank.stats('movieGraph', { relationshipWeightProperty: 'weight', maxIterations: 100 })
YIELD ranIterations, didConverge, centralityDistribution
RETURN ranIterations, didConverge,
       round(centralityDistribution.min, 3) AS min_score,
       round(centralityDistribution.mean, 3) AS mean_score,
       round(centralityDistribution.max, 3) AS max_score;

// Step 3b. Top-10 movies by PageRank next to their raw popularity
CALL gds.pageRank.stream('movieGraph', { relationshipWeightProperty: 'weight', maxIterations: 100 })
YIELD nodeId, score
WITH gds.util.asNode(nodeId) AS m, score
RETURN m.title AS title, m.year AS year, round(score, 3) AS pagerank,
       COUNT { (m)<-[:RATED]-() } AS ratings_count,
       COUNT { (m)-[:CO_RATED]-() } AS co_rated_degree
ORDER BY score DESC
LIMIT 10;

// Step 3c. Same movies ranked by popularity only, to compare the two lists
MATCH (m:Movie) WHERE (m)-[:CO_RATED]-()
RETURN m.title AS title, COUNT { (m)<-[:RATED]-() } AS ratings_count
ORDER BY ratings_count DESC
LIMIT 10;

// Step 4. Cleanup
CALL gds.graph.drop('movieGraph');
MATCH ()-[co:CO_RATED]-() DELETE co;

// ===============================================================
// 5.2 Louvain on the user similarity graph
// (threshold rating = 5: with >= 4 the user-user join does not fit in the transaction memory limit)
// ===============================================================
MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating = 5 AND r2.rating = 5 AND id(u1) < id(u2)
WITH u1, u2, count(m) AS weight
WITH u1, u2, weight
ORDER BY weight DESC
LIMIT 50000
MERGE (u1)-[sim:SIMILAR]-(u2)
// cost = 1 / weight is used by Dijkstra in 5.3: a higher similarity must mean a shorter edge
SET sim.weight = weight, sim.cost = 1.0 / weight;

CALL gds.graph.project(
  'userSimilarity',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: ['weight', 'cost'] } }
)
YIELD graphName, nodeCount, relationshipCount;

// Step 3. Run Louvain, community id is written to u.community
CALL gds.louvain.write('userSimilarity', { relationshipWeightProperty: 'weight', writeProperty: 'community' })
YIELD communityCount, modularity, nodePropertiesWritten
RETURN communityCount, round(modularity, 4) AS modularity, nodePropertiesWritten;

// Step 4a. Sizes of communities among users that have at least one SIMILAR edge
MATCH (u:User) WHERE (u)-[:SIMILAR]-()
WITH u.community AS community, count(*) AS size
ORDER BY size DESC
LIMIT 10
RETURN community, size;

MATCH (u:User) WHERE (u)-[:SIMILAR]-()
WITH u.community AS community, count(*) AS size
RETURN count(*) AS connected_communities, sum(size) AS users_in_graph;

// Step 4b. Three most popular genres per community (ratings >= 4)
MATCH (u:User) WHERE (u)-[:SIMILAR]-()
WITH u.community AS community, count(*) AS size
ORDER BY size DESC
LIMIT 10
MATCH (v:User {community: community})-[r:RATED]->(:Movie)-[:HAS_GENRE]->(g:Genre)
WHERE r.rating >= 4
WITH community, size, g.name AS genre, count(*) AS liked
ORDER BY community, liked DESC
WITH community, size, collect(genre + ' (' + liked + ')')[0..3] AS top_genres
RETURN community, size, top_genres
ORDER BY size DESC;

// Step 4c. Same comparison but as lift: share of the genre inside the community / share among all users' liked ratings
MATCH (:User)-[r:RATED]->(:Movie)-[:HAS_GENRE]->(g:Genre)
WHERE r.rating >= 4
WITH g.name AS genre, count(*) AS liked
WITH collect({genre: genre, liked: liked}) AS rows, sum(liked) AS total
UNWIND rows AS row
WITH row.genre AS genre, toFloat(row.liked) / total AS global_share
WITH collect({genre: genre, share: global_share}) AS global
MATCH (u:User) WHERE (u)-[:SIMILAR]-()
WITH global, u.community AS community, count(*) AS size
ORDER BY size DESC
LIMIT 4
MATCH (v:User {community: community})-[r:RATED]->(:Movie)-[:HAS_GENRE]->(g:Genre)
WHERE r.rating >= 4
WITH global, community, size, g.name AS genre, count(*) AS liked
WITH global, community, size, collect({genre: genre, liked: liked}) AS rows, sum(liked) AS total
UNWIND rows AS row
WITH community, size, row.genre AS genre, (toFloat(row.liked) / total) / [x IN global WHERE x.genre = row.genre | x.share][0] AS lift
ORDER BY community, lift DESC
WITH community, size, collect(genre + ' x' + toString(round(lift, 2)))[0..3] AS most_overrepresented
RETURN community, size, most_overrepresented
ORDER BY size DESC;

// Step 4d. Demographics of the biggest communities
MATCH (u:User) WHERE (u)-[:SIMILAR]-()
WITH u.community AS community, count(*) AS size, avg(u.age) AS avg_age,
     avg(CASE u.gender WHEN 'M' THEN 1.0 ELSE 0.0 END) AS share_male
ORDER BY size DESC
LIMIT 10
RETURN community, size, round(avg_age, 1) AS avg_age, round(share_male, 2) AS share_male;

// Step 5. Cleanup (the projection for 5.3 is created again below)
CALL gds.graph.drop('userSimilarity');

// ===============================================================
// 5.3 Dijkstra between users (SIMILAR edges from 5.2 are still in the database)
// ===============================================================
CALL gds.graph.project(
  'userGraph',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: ['weight', 'cost'] } }
)
YIELD graphName, nodeCount, relationshipCount;

// Several pairs: users from different communities and the biggest hubs
UNWIND [[5614, 4277], [2909, 4277], [5614, 2909], [1586, 5614], [1842, 3029], [1586, 2909]] AS pair
MATCH (a:User {userId: pair[0]}), (b:User {userId: pair[1]})
CALL gds.shortestPath.dijkstra.stream('userGraph', { sourceNode: a, targetNode: b, relationshipWeightProperty: 'cost' })
YIELD totalCost, nodeIds
RETURN a.userId AS source, b.userId AS target, size(nodeIds) - 1 AS hops, round(totalCost, 4) AS total_cost,
       [id IN nodeIds | gds.util.asNode(id).userId] AS path;

// Average number of hops over a systematic sample of connected users (every 20th user, consecutive pairs)
MATCH (u:User) WHERE (u)-[:SIMILAR]-()
WITH u ORDER BY u.userId
WITH collect(u) AS users
WITH [i IN range(0, size(users) - 1, 20) | users[i]] AS sample
UNWIND range(0, size(sample) - 2) AS i
WITH sample[i] AS a, sample[i + 1] AS b
CALL gds.shortestPath.dijkstra.stream('userGraph', { sourceNode: a, targetNode: b, relationshipWeightProperty: 'cost' })
YIELD nodeIds
WITH size(nodeIds) - 1 AS hops
RETURN count(*) AS pairs, round(avg(hops), 2) AS avg_hops, min(hops) AS min_hops, max(hops) AS max_hops;

// Cleanup
CALL gds.graph.drop('userGraph');
MATCH ()-[sim:SIMILAR]-() DELETE sim;
MATCH (u:User) REMOVE u.community;
