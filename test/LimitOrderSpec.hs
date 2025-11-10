{-# LANGUAGE OverloadedStrings #-}

module LimitOrderSpec where

import Test.Hspec
import Plutus.V2.Ledger.Api
import PlutusTx
import LimitOrder.Types
import LimitOrder.Validator
import LimitOrder.Helpers

spec :: Spec
spec = describe "Limit Order Contract" $ do
    describe "Helper Functions" $ do
        it "validates buy order prices correctly" $ do
            let isValid = isValidPrice 100 1 95 1 Buy  
            isValid `shouldBe` True
        
        it "rejects buy orders above limit price" $ do
            let isValid = isValidPrice 100 1 105 1 Buy  
            isValid `shouldBe` False
        
        it "validates sell order prices correctly" $ do
            let isValid = isValidPrice 100 1 105 1 Sell  
            isValid `shouldBe` True
        
        it "rejects sell orders below limit price" $ do
            let isValid = isValidPrice 100 1 95 1 Sell  
            isValid `shouldBe` False
        
        it "calculates fill amounts correctly for buy orders" $ do
            let order = createOrderDatum "owner" (AssetClass (adaSymbol, adaToken)) (AssetClass (tokenSymbol, tokenName)) Buy 100 1 1000 GTC Nothing True 10 "feeRecipient"
                result = calculateFillAmounts order 100 95 1
            frBaseAmount result `shouldBe` 100
            frQuoteAmount result `shouldBe` 9500  
            frFeeAmount result `shouldBe` 95      
            frRemainingAfter result `shouldBe` 900
    
    describe "Order Validation" $ do
        it "allows valid fill amounts" $ do
            let order = createOrderDatum "owner" (AssetClass (adaSymbol, adaToken)) (AssetClass (tokenSymbol, tokenName)) Buy 100 1 1000 GTC Nothing True 10 "feeRecipient"
                isValid = isValidFill order 100 95 1
            isValid `shouldBe` True
        
        it "rejects overfill amounts" $ do
            let order = createOrderDatum "owner" (AssetClass (adaSymbol, adaToken)) (AssetClass (tokenSymbol, tokenName)) Buy 100 1 1000 GTC Nothing True 10 "feeRecipient"
                isValid = isValidFill order 1100 95 1
            isValid `shouldBe` False
        
        it "enforces FOK orders" $ do
            let order = createOrderDatum "owner" (AssetClass (adaSymbol, adaToken)) (AssetClass (tokenSymbol, tokenName)) Buy 100 1 1000 FOK Nothing False 10 "feeRecipient"
                partialFill = isValidFill order 500 95 1
                fullFill = isValidFill order 1000 95 1
            partialFill `shouldBe` False
            fullFill `shouldBe` True

  where
    tokenSymbol = "token"
    tokenName = "TEST"