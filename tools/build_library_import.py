"""Package reviewed cards and server-side navigation tags, leaving original cards intact."""
import argparse
import json
from pathlib import Path


def read(path): return json.loads(path.read_text(encoding='utf-8'))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ['cards','manifest','profile','seed','output']:
        parser.add_argument('--'+name,type=Path,required=True)
    parser.add_argument('--existing-manifest',type=Path,action='append',default=[])
    args=parser.parse_args()
    cards,manifest,profile,seed=map(read,[args.cards,args.manifest,args.profile,args.seed])
    if profile.get('duplicates'):
        raise ValueError('This source requires reviewed deduplication and source-number mapping; '
                         'do not allocate a new card for every source number')
    first,count=profile['first_id'],profile['count']
    assert manifest['source_sha256']==profile['source_sha256']
    assert manifest['first_id']==first and manifest['count']==count
    assert [q['id'] for q in cards]==list(range(first,first+count))
    assert len({m['id'] for m in seed})==len(seed)
    assert not {q['id'] for q in cards}.intersection(m['id'] for m in seed)
    for existing in map(read,args.existing_manifest):
        for m in seed:
            if existing['first_id']<=m['id']<=existing['last_id']:
                m['sourceSHA256']=existing['source_sha256']
    for m in seed:
        domains=[]
        if any('方程' in t or '不等式' in t for t in m['topics']): domains.append('方程与不等式')
        if any('几何' in t for t in m['topics']): domains.append('图形与几何')
        if any('数轴' in t for t in m['topics']): domains.append('数与式')
        if domains: m['domains']=domains
    metadata=seed+[dict(id=q['id'],topics=profile['topics'],models=profile['models'],domains=profile['domains'],
                        source=profile['source'],sourceNumber=q['id']-first+1,sourceSHA256=profile['source_sha256']) for q in cards]
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(dict(questions=cards,metadata=metadata),ensure_ascii=False,separators=(',',':')),encoding='utf-8')
    print(f'Packaged {len(cards)} reviewed cards, IDs {first}-{first+count-1}, and {len(metadata)} metadata records')


if __name__=='__main__':main()
