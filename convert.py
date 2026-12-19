import csv
from pathlib import Path

SOURCE_DIR = Path('ml-1m')
TARGET_DIR = Path('import')

# file name -> (csv name, header, number of leading columns to keep)
FILES = {
  'movies.dat': ('movies.csv', ['movieId', 'title', 'genres'], 3),
  'ratings.dat': ('ratings.csv', ['userId', 'movieId', 'rating', 'timestamp'], 4),
  'users.dat': ('users.csv', ['userId', 'gender', 'age', 'occupation'], 4),
}


def convert(source: Path, target: Path, header: list[str], columns: int) -> int:
  rows = 0

  with open(source, encoding='latin-1') as f_in, \
       open(target, 'w', newline='', encoding='utf-8') as f_out:
    writer = csv.writer(f_out)
    writer.writerow(header)

    for line in f_in:
      parts = line.strip().split('::')
      writer.writerow(parts[:columns])
      rows += 1

  return rows


TARGET_DIR.mkdir(exist_ok=True)

for dat_name, (csv_name, header, columns) in FILES.items():
  count = convert(SOURCE_DIR / dat_name, TARGET_DIR / csv_name, header, columns)
  print(f'{dat_name} -> import/{csv_name}: {count} rows')
