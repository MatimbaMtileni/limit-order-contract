{-# LANGUAGE BangPatterns #-}

module LimitOrder.Validator where

import Plutus.V2.Ledger.Api
import Plutus.V2.Ledger.Contexts
import PlutusTx
import PlutusTx.Prelude hiding (Semigroup(..), unless)
import LimitOrder.Types
import LimitOrder.Helpers

{-# INLINABLE mkOrderValidator #-}
mkOrderValidator :: OrderParams -> OrderDatum -> OrderAction -> ScriptContext -> Bool
mkOrderValidator params datum redeemer ctx =
    case redeemer of
        Fill amount priceNum priceDen feeRebate ->
            validateFill params datum amount priceNum priceDen feeRebate ctx
            
        Cancel ->
            validateCancel datum ctx
            
        Update newRemaining newFeeRebate ->
            validateUpdate params datum newRemaining newFeeRebate ctx
  where
    info = scriptContextTxInfo ctx
    
    {-# INLINABLE validateFill #-}
    validateFill :: OrderParams -> OrderDatum -> Integer -> Integer -> Integer -> Integer -> ScriptContext -> Bool
    validateFill params' order amount priceNum priceDen feeRebate ctx' =
        traceIfFalse "Invalid fill amount" (amount > 0) &&
        traceIfFalse "Insufficient remaining" (amount <= odRemaining order) &&
        traceIfFalse "Invalid price" (isValidPrice (odLimitNum order) (odLimitNum order) priceNum priceDen (odSide order)) &&
        traceIfFalse "Time in force violation" (validateTimeInForce order amount) &&
        traceIfFalse "Order expired" (not (isExpiredWithContext order ctx')) &&
        traceIfFalse "Partial fills not allowed" (odPartialFill order || amount == odRemaining order) &&
        traceIfFalse "Invalid fee rebate" (feeRebate >= 0 && feeRebate <= odFeeBps order) &&
        traceIfFalse "Asset transfer validation failed" (validateAssetTransfers order amount priceNum priceDen feeRebate ctx')
    
    {-# INLINABLE validateCancel #-}
    validateCancel :: OrderDatum -> ScriptContext -> Bool
    validateCancel order ctx' =
        traceIfFalse "Only owner can cancel" (txSignedBy (scriptContextTxInfo ctx') (odOwner order)) &&
        traceIfFalse "No remaining quantity to cancel" (odRemaining order > 0) &&
        traceIfFalse "Cannot cancel expired order" (not (isExpiredWithContext order ctx')) &&
        traceIfFalse "Invalid cancel output" (validateCancelOutput order ctx')
    
    {-# INLINABLE validateUpdate #-}
    validateUpdate :: OrderParams -> OrderDatum -> Integer -> Integer -> ScriptContext -> Bool
    validateUpdate params' order newRemaining newFeeRebate ctx' =
        traceIfFalse "Only owner can update" (txSignedBy (scriptContextTxInfo ctx') (odOwner order)) &&
        traceIfFalse "Invalid remaining amount" (newRemaining >= 0 && newRemaining <= odQuantity order) &&
        traceIfFalse "Invalid fee rebate" (newFeeRebate >= 0 && newFeeRebate <= opMaxFeeBps params') &&
        traceIfFalse "Order expired" (not (isExpiredWithContext order ctx')) &&
        traceIfFalse "Invalid update output" (validateUpdateOutput order newRemaining newFeeRebate ctx')
    
    {-# INLINABLE isExpiredWithContext #-}
    isExpiredWithContext :: OrderDatum -> ScriptContext -> Bool
    isExpiredWithContext order ctx' =
        case odTimeInForce order of
            GTD -> case odExpiration order of
                Just expiry -> 
                    let validRange = txInfoValidRange (scriptContextTxInfo ctx')
                    in not (validRange `contains` to expiry)
                Nothing -> False
            _ -> False
    
    {-# INLINABLE validateAssetTransfers #-}
    validateAssetTransfers :: OrderDatum -> Integer -> Integer -> Integer -> Integer -> ScriptContext -> Bool
    validateAssetTransfers order amount priceNum priceDen feeRebate ctx' =
        let (baseAmount, quoteAmount, totalFee) = calculateAssetAmounts order amount
            actualFee = totalFee - (totalFee * feeRebate `quotient` 10000)
            netQuoteAmount = quoteAmount - actualFee
        in
        case odSide order of
            Buy ->
                traceIfFalse "Invalid buy transfer" $
                    validateBuyTransfers order baseAmount netQuoteAmount actualFee ctx'
            Sell ->
                traceIfFalse "Invalid sell transfer" $
                    validateSellTransfers order baseAmount quoteAmount actualFee ctx'
    
    {-# INLINABLE validateBuyTransfers #-}
    validateBuyTransfers :: OrderDatum -> Integer -> Integer -> Integer -> ScriptContext -> Bool
    validateBuyTransfers order baseAmount quoteAmount fee ctx' =
        let valueToMaker = assetClassValue (odBase order) baseAmount
            valueToTaker = assetClassValue (odQuote order) quoteAmount
            valueToFeeRecipient = assetClassValue (odQuote order) fee
        in
        traceIfFalse "Invalid buy output" (validateOrderOutput order (odRemaining order - baseAmount) ctx') &&
        validateValueTransfers valueToMaker valueToTaker valueToFeeRecipient ctx'
    
    {-# INLINABLE validateSellTransfers #-}
    validateSellTransfers :: OrderDatum -> Integer -> Integer -> Integer -> ScriptContext -> Bool
    validateSellTransfers order baseAmount quoteAmount fee ctx' =
        let valueToMaker = assetClassValue (odQuote order) (quoteAmount - fee)
            valueToTaker = assetClassValue (odBase order) baseAmount
            valueToFeeRecipient = assetClassValue (odQuote order) fee
        in
        traceIfFalse "Invalid sell output" (validateOrderOutput order (odRemaining order - baseAmount) ctx') &&
        validateValueTransfers valueToMaker valueToTaker valueToFeeRecipient ctx'
    
    {-# INLINABLE validateValueTransfers #-}
    validateValueTransfers :: Value -> Value -> Value -> ScriptContext -> Bool
    validateValueTransfers toMaker toTaker toFeeRecipient ctx' =
        let info = scriptContextTxInfo ctx'
            inputs = txInfoInputs info
            outputs = txInfoOutputs info
        in
        valuePaidTo info (odOwner datum) `geq` toMaker &&
        valuePaidTo info (odFeeRecipient datum) `geq` toFeeRecipient
        
    
    {-# INLINABLE validateOrderOutput #-}
    validateOrderOutput :: OrderDatum -> Integer -> ScriptContext -> Bool
    validateOrderOutput order newRemaining ctx' =
        case getContinuingOutputs ctx' of
            [output] -> 
                if newRemaining > 0
                then 
                    let newDatum = order { odRemaining = newRemaining }
                    in txOutDatum output == Datum (toBuiltinData newDatum)
                else
                    True  
            [] -> newRemaining == 0  
            _ -> False
    
    {-# INLINABLE validateCancelOutput #-}
    validateCancelOutput :: OrderDatum -> ScriptContext -> Bool
    validateCancelOutput order ctx' =
        case odSide order of
            Buy ->
                let refundAmount = odRemaining order * odLimitNum order `quotient` odLimitDen order
                    refundValue = assetClassValue (odQuote order) refundAmount
                in valuePaidTo info (odOwner order) `geq` refundValue
            Sell ->
                let refundValue = assetClassValue (odBase order) odRemaining order
                in valuePaidTo info (odOwner order) `geq` refundValue
    
    {-# INLINABLE validateUpdateOutput #-}
    validateUpdateOutput :: OrderDatum -> Integer -> Integer -> ScriptContext -> Bool
    validateUpdateOutput order newRemaining newFeeRebate ctx' =
        case getContinuingOutputs ctx' of
            [output] -> 
                let updatedOrder = order 
                        { odRemaining = newRemaining
                        , odFeeBps = newFeeRebate
                        }
                in txOutDatum output == Datum (toBuiltinData updatedOrder)
            _ -> False

-- Compile the validator
orderValidator :: OrderParams -> Validator
orderValidator params = mkValidatorScript $
    $$(PlutusTx.compile [|| 
        \p d r ctx -> 
            check (mkOrderValidator 
                (unsafeFromBuiltinData p)
                (unsafeFromBuiltinData d) 
                (unsafeFromBuiltinData r)
                (unsafeFromBuiltinData ctx))
    ||])

validatorHash :: OrderParams -> ValidatorHash
validatorHash params = Ledger.validatorHash (orderValidator params)

validatorAddress :: OrderParams -> Address
validatorAddress params = scriptHashAddress (validatorHash params)