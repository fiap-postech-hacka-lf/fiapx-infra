#!/usr/bin/env python3
"""Gera URLs pré-assinadas do S3 para a PoC (T3.09). Saída: uma linha JSON.

A URL é uma credencial de portador: não versionar nem salvar nas evidências.
"""
import argparse
import json

import boto3
from botocore.config import Config


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("operacao", choices=["put", "post", "get"])
    p.add_argument("--bucket", required=True)
    p.add_argument("--chave", required=True)
    p.add_argument("--bytes", type=int, help="tamanho exato (put) ou máximo (post)")
    p.add_argument("--minimo", type=int, help="tamanho mínimo do post (padrão: --bytes)")
    p.add_argument("--tipo", default="video/mp4")
    p.add_argument("--if-none-match", action="store_true")
    p.add_argument("--expira", type=int, default=900)
    p.add_argument("--regiao", default="us-east-1")
    a = p.parse_args()
    if a.operacao != "get" and a.bytes is None:
        p.error("--bytes é obrigatório no put e no post")

    sessao = boto3.session.Session(region_name=a.regiao)
    # Endpoint regional: o global pode redirecionar um bucket novo e quebrar o CORS.
    s3 = sessao.client(
        "s3",
        endpoint_url=f"https://s3.{a.regiao}.amazonaws.com",
        config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}),
    )
    saida = {}
    if a.operacao == "put":
        params = {"Bucket": a.bucket, "Key": a.chave, "ContentLength": a.bytes, "ContentType": a.tipo}
        if a.if_none_match:
            params["IfNoneMatch"] = "*"
        saida["url"] = s3.generate_presigned_url("put_object", Params=params, ExpiresIn=a.expira)
    elif a.operacao == "get":
        saida["url"] = s3.generate_presigned_url(
            "get_object", Params={"Bucket": a.bucket, "Key": a.chave}, ExpiresIn=a.expira
        )
    else:
        minimo = a.bytes if a.minimo is None else a.minimo
        saida = s3.generate_presigned_post(
            a.bucket,
            a.chave,
            Fields={"Content-Type": a.tipo},
            Conditions=[{"Content-Type": a.tipo}, ["content-length-range", minimo, a.bytes]],
            ExpiresIn=a.expira,
        )

    expira = getattr(sessao.get_credentials(), "_expiry_time", None)
    saida["credencial_expira"] = expira.isoformat() if expira else None
    print(json.dumps(saida))


if __name__ == "__main__":
    main()
