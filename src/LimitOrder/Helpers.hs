{-# LANGUAGE BangPatterns #-}

module LimitOrder.Helpers where

import Plutus.V2.Ledger.Api
import Plutus.V2.Ledger.Contexts
import PlutusTx
import PlutusTx.Prelude hiding (Semigroup(..), unless)
import LimitOrder.Types

{-# INLINABLE isValidPrice #-}
isValidPrice :: Integer -> Integer -> Integer -> Integer -> OrderSide -> Bool
isValidPrice limitNum limitDen execNum execDen side =
    let limitPrice = limitNum `divide` limitDen
        execPrice = execNum `divide` execDen
    in case side of
        Buy -> execPrice <= limitPrice  
        Sell -> execPrice >= limitPrice  
  where
    divide a b = if b == 0 then 0 else a `quotient` b

{-# INLINABLE calculateFillAmounts #-}
calculateFillAmounts :: OrderDatum -> Integer -> Integer -> Integer -> FillResult
calculateFillAmounts order amount priceNum priceDen =
    let baseAmount = case odSide order of
            Buy -> amount
            Sell -> amount
        
        quoteAmount = case odSide order of
            Buy -> amount * priceNum `quotient` priceDen
            Sell -> amount * priceNum `quotient` priceDen
        
        feeAmount = quoteAmount * odFeeBps order `quotient` 10000
        remainingAfter = odRemaining order - amount
    in FillResult
        { frBaseAmount = baseAmount
        , frQuoteAmount = quoteAmount
        , frFeeAmount = feeAmount
        , frRemainingAfter = remainingAfter
        }

{-# INLINABLE isValidFill #-}
isValidFill :: OrderDatum -> Integer -> Integer -> Integer -> Bool
isValidFill order amount priceNum priceDen =
    amount > 0 &&
    amount <= odRemaining order &&
    priceNum > 0 && 
    priceDen > 0 &&
    isValidPrice (odLimitNum order) (odLimitDen order) priceNum priceDen (odSide order) &&
    (odPartialFill order || amount == odRemaining order) && 
    not (isExpired order)

{-# INLINABLE isExpired #-}
isExpired :: OrderDatum -> Bool
isExpired order = case odTimeInForce order of
    GTD -> case odExpiration order of
        Just expiry -> txInfoValidRange (scriptContextTxInfo ctx) `contains` to (expiry - 1)
        Nothing -> False
    _ -> False
  where
    ctx = error "Context needed" 

{-# INLINABLE validateTimeInForce #-}
validateTimeInForce :: OrderDatum -> Integer -> Bool
validateTimeInForce order fillAmount =
    case odTimeInForce order of
        IOC -> fillAmount > 0  
        FOK -> fillAmount == odRemaining order  
        _ -> True  

{-# INLINABLE calculateAssetAmounts #-}
calculateAssetAmounts :: OrderDatum -> Integer -> (Integer, Integer, Integer)
calculateAssetAmounts order fillAmount =
    let baseAmount = fillAmount
        quoteAmount = fillAmount * odLimitNum order `quotient` odLimitDen order
        feeAmount = quoteAmount * odFeeBps order `quotient` 10000
    in (baseAmount, quoteAmount, feeAmount)

{-# INLINABLE getOrderValue #-}
getOrderValue :: OrderDatum -> Integer
getOrderValue order =
    odRemaining order * odLimitNum order `quotient` odLimitDen order

{-# INLINABLE createOrderDatum #-}
createOrderDatum ::
    PubKeyHash -> AssetClass -> AssetClass -> OrderSide ->
    Integer -> Integer -> Integer -> TimeInForce -> 
    Maybe POSIXTime -> Bool -> Integer -> PubKeyHash -> OrderDatum
createOrderDatum owner base quote side limitNum limitDen qty tif expiration partialFill feeBps feeRecipient =
    OrderDatum
        { odOwner = owner
        , odBase = base
        , odQuote = quote
        , odSide = side
        , odLimitNum = limitNum
        , odLimitDen = limitDen
        , odQuantity = qty
        , odRemaining = qty
        , odTimeInForce = tif
        , odExpiration = expiration
        , odPartialFill = partialFill
        , odFeeBps = feeBps
        , odFeeRecipient = feeRecipient
        }

{-# INLINABLE updateOrderRemaining #-}
updateOrderRemaining :: OrderDatum -> Integer -> OrderDatum
updateOrderRemaining order newRemaining =
    order { odRemaining = newRemaining }

{-# INLINABLE canCancel #-}
canCancel :: OrderDatum -> PubKeyHash -> Bool
canCancel order signer =
    odOwner order == signer && odRemaining order > 0 && not (isExpired order)