import CryptoKit
import Foundation

// Checks Push.swift's encryption against the worked example in RFC 8291 section 5. Run by test.sh.
let body = try encrypt(Data("When I grow up, I want to be a watermelon".utf8),
                       ua: unb64url("BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4")!,
                       auth: unb64url("BTBZMqHH6r4Tts7J_aSIgg")!,
                       local: P256.KeyAgreement.PrivateKey(rawRepresentation: unb64url("yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")!),
                       salt: unb64url("DGv6ra1nlYgDCS1FRnbzlw")!)
let expected = "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN"
if b64url(body) == expected { print("ok   push: encryption matches RFC 8291") } else { print("FAIL push: encryption\n" + b64url(body)); exit(1) }
