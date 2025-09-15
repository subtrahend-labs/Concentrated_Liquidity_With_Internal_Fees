classdef ConLiq_IntFees_Class < handle
    
    
    properties
        tickSpacing  % 0.0001
        i_curr  % current tick
        tickMap % mapping to tick structs
        userStampMap % keeps a list of initial stamps for each LP
        sqrtPrice_curr  % current square root price
        feeSize  % 0.003 
        activeTicks  % list of active ticks for analysis/troubleshooting
        liquidity_curr  % the current net liquidity
        userPositions % array of [i_lower,i_upper,liquidity,ID] per user
        reserves0  % reserves of token0
        reserves1  % reserves of token1
        minTick    % minimum possible tick
        maxTick    % maximum possible tick
        sqrtPriceMin   % mininum possible price
        sqrtPriceMax   % maximum possible pricd
        numActiveTicks  % number of active ticks
        printStuff  % printing swap information for analysis/troubleshooting
        plotJourney  % plotting the state at each swap for analysis/troubleshooting
    end
    
    %%%%%%%%%%%%%%%%%%%%%%%% BEGIN METHODS %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

    methods
        
        % -------------------------------------------------- %
        function[sqrtP] = tickToSqrtPrice(obj,i)
            sqrtP = (1+obj.tickSpacing)^(i/2);
        end

        % -------------------------------------------------- %
        function[i] = sqrtPriceToTick(obj,sqrtP)
            i = floor(log(sqrtP)/log(1+obj.tickSpacing))*2;
        end

        % -------------------------------------------------- %
        function[userPositions] = tickifyPricePositions(obj,pricePositions)
            userPositions = pricePositions;
            for n=1:length(pricePositions(:,1))
                userPositions(n,1) = obj.sqrtPriceToTick(sqrt(pricePositions(n,1)));
                userPositions(n,2) = obj.sqrtPriceToTick(sqrt(pricePositions(n,2)));
            end
        end


        % -------------------------------------------------- %
        function[pricePositions] = priceifyUserPositions(obj,userPositions)
            pricePositions = userPositions;
            for n=1:length(pricePositions(:,1))
                pricePositions(n,1) = obj.tickToSqrtPrice(userPositions(n,1));
                pricePositions(n,2) = obj.tickToSqrtPrice(userPositions(n,2));
            end
            pricePositions(:,1:2) = pricePositions(:,1:2).^2;
        end


        % -------------------------------------------------- %
        function[token0,token1] = convertPosToTokens(obj,L,sqrtPa,sqrtPb)
            if obj.sqrtPrice_curr < sqrtPa
                token0 = L*(1/sqrtPa - 1/sqrtPb);
                token1 = 0;
            elseif obj.sqrtPrice_curr > sqrtPb
                token0 = 0;
                token1 = L*(sqrtPb - sqrtPa);
            else
                token0 = L*(1/obj.sqrtPrice_curr - 1/sqrtPb);
                token1 = L*(obj.sqrtPrice_curr - sqrtPa);
            end
        end

        % -------------------------------------------------- %
        function setProtocolPosition(obj,liquidity,price)                        
            % ---------- do tickMap thang -------------------
            % lower edge
            sMin = struct();
            sMin.accumulator = 1;
            sMin.liquidityNet = liquidity;
            sMin.liquidityGross = liquidity;
            sMin.isLowerEdge = 1;
            sMin.isUpperEdge = 0;
            sMin.nextTick = obj.maxTick;
            % upper edge
            sMax = struct();
            sMax.accumulator = 1;
            sMax.liquidityNet = -liquidity;
            sMax.liquidityGross = liquidity;
            sMax.isLowerEdge = 0;
            sMax.isUpperEdge = 1;
            sMax.prevTick = obj.minTick;
            obj.tickMap = containers.Map({obj.minTick,obj.maxTick},{sMin,sMax});
        end


            

        % -------------------------------------------------- %
        function initializePool(obj,tickSpacing,feeSize,price,liquidity)
            
            % initialize variables            
            obj.tickSpacing = tickSpacing;
            obj.feeSize = feeSize;            
            obj.minTick = -10^10;
            obj.maxTick = 10^10;  
            obj.sqrtPriceMin = 10^(10);
            obj.sqrtPriceMax = 10^(-10);
            obj.activeTicks = [];
            obj.numActiveTicks = 0;
            obj.i_curr = obj.minTick;
            obj.sqrtPrice_curr = sqrt(price);              
            obj.liquidity_curr = 0;
            obj.reserves0 = 0; 
            obj.reserves1 = 0;  
            obj.printStuff = 0; 
            obj.setProtocolPosition(liquidity,price)
            obj.userStampMap = containers.Map('KeyType','double','ValueType','any');
        end


        % -------------------------------------------------- %
        function loadUpUserPositions(obj,userPositions)
            % populate the users with some intial positions
            for n=1:length(userPositions(:,1))
                obj.addLP(userPositions(n,:));       
            end                         
        end


        % -------------------------------------------------- %
        function[sqrtPriceEdge] = getSqrtPriceEdge(obj,zeroForOne)
            if zeroForOne
                sqrtPriceEdge = obj.tickToSqrtPrice(obj.i_curr);
            else
                sqrtPriceEdge = obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);
            end
        end

        % -------------------------------------------------- %
        function[sqrtPriceTarget] = getSqrtPriceTarget(obj,zeroForOne,delta_in)
            if obj.liquidity_curr>0            
                if zeroForOne                
                    sqrtPriceTarget = 1/(delta_in/obj.liquidity_curr + 1/obj.sqrtPrice_curr);
                else                   
                    sqrtPriceTarget = (delta_in/obj.liquidity_curr + obj.sqrtPrice_curr);
                end
            else
                sqrtPriceTarget = obj.sqrtPrice_curr;                
            end
        end

        % -------------------------------------------------- %
        function[sqrtPriceTarget] = getSqrtPriceTargetAlt(obj,zeroForOne,delta_in)
            if obj.liquidity_curr>0  
                L = obj.liquidity_curr;
                if zeroForOne                
                    sqrtPriceMP = 1/obj.sqrtPrice_curr;
                    sqrtPricePM = obj.sqrtPrice_curr;
                    sqrtPriceEdgeMP = 1/obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);
                    sqrtPriceEdgePM = obj.tickToSqrtPrice(obj.i_curr);
                else 
                    sqrtPriceMP = obj.sqrtPrice_curr;
                    sqrtPricePM = 1/obj.sqrtPrice_curr;
                    sqrtPriceEdgeMP = obj.tickToSqrtPrice(obj.i_curr);
                    sqrtPriceEdgePM = 1/obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);                    
                end
                delIn = delta_in/L;
                delOut = sqrtPricePM*delIn/(sqrtPriceMP/(1-obj.feeSize)+delIn);
                b1 = sqrtPriceMP-sqrtPriceEdgeMP + delIn;
                b2 = sqrtPricePM-sqrtPriceEdgePM - delOut;
                b3 = b2/b1;
                b4 = (sqrtPriceEdgePM-b3*sqrtPriceEdgeMP)/2;
                b5 = b4 + sqrt(b4^2+b3);
                if zeroForOne
                    sqrtPriceTarget = b5;
                else
                    sqrtPriceTarget = 1/b5;
                end
            else
                sqrtPriceTarget = obj.sqrtPrice_curr;                
            end
        end


        % -------------------------------------------------- %
        function[delta_in] = getDeltaIn(obj,zeroForOne,sqrtPriceTarget)
            if zeroForOne
                delta_in = obj.liquidity_curr*(1/sqrtPriceTarget - 1/obj.sqrtPrice_curr);
	        else
		        delta_in = obj.liquidity_curr*( sqrtPriceTarget - obj.sqrtPrice_curr );
            end
        end


        % -------------------------------------------------- %
        function[delta_in] = getDeltaInAlt(obj,zeroForOne,sqrtPriceTarget,atEdge)
            if atEdge
                if zeroForOne
                    sqrtPriceMP = 1/obj.sqrtPrice_curr;
                    sqrtPriceEdgePM = obj.tickToSqrtPrice(obj.i_curr);
                else
                    sqrtPriceMP = obj.sqrtPrice_curr;
                    sqrtPriceEdgePM = 1/obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);                   
                end
                delta_in = obj.liquidity_curr*(1/sqrtPriceEdgePM-sqrtPriceMP)/(1-obj.feeSize);
            else            
                if zeroForOne                
                    sqrtPriceMP = 1/obj.sqrtPrice_curr;
                    sqrtPricePM = obj.sqrtPrice_curr;
                    sqrtPriceEdgeMP = 1/obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);
                    sqrtPriceEdgePM = obj.tickToSqrtPrice(obj.i_curr);
                    sqrtPriceTargetMP = 1/sqrtPriceTarget;
                    sqrtPriceTargetPM = sqrtPriceTarget;
                else 
                    sqrtPriceMP = obj.sqrtPrice_curr;
                    sqrtPricePM = 1/obj.sqrtPrice_curr;
                    sqrtPriceEdgeMP = obj.tickToSqrtPrice(obj.i_curr);
                    sqrtPriceEdgePM = 1/obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);
                    sqrtPriceTargetMP = sqrtPriceTarget;
                    sqrtPriceTargetPM = 1/sqrtPriceTarget;
                end
                a1 = sqrtPriceMP-sqrtPriceEdgeMP;
                a2 = sqrtPricePM-sqrtPriceEdgePM;
                a3 = sqrtPricePM;
                a4 = sqrtPriceMP/(1-obj.feeSize);
                a5 = sqrtPriceTargetMP-sqrtPriceEdgeMP;
                a6 = sqrtPriceTargetPM-sqrtPriceEdgePM;
                a7 = a5/a6;
                a8 = -(a1+a4+a7*(a3-a2))/2;
                a9 = a4*(a1-a2*a7);
                m = a8+sqrt(a8^2-a9);
                delta_in = m*obj.liquidity_curr;
            end
        end

        

        % -------------------------------------------------- %
        function[delta_out] = convertDeltas(obj,zeroForOne,delta_in)
            if delta_in>0
                if zeroForOne
                    delta_out = (obj.liquidity_curr*obj.sqrtPrice_curr*delta_in)... 
                                 /(obj.liquidity_curr/obj.sqrtPrice_curr + delta_in);
                else
                    delta_out = (obj.liquidity_curr/obj.sqrtPrice_curr*delta_in)... 
                                /(obj.liquidity_curr*obj.sqrtPrice_curr + delta_in);
                end
            else
                delta_out = 0;
            end
        end


        % -------------------------------------------------- %
        function[delta_out] = convertDeltasAlt(obj,zeroForOne,delta_in)
            if delta_in>0
                delIn = delta_in*(1-obj.feeSize);
                if zeroForOne
                    delta_out = (obj.liquidity_curr*obj.sqrtPrice_curr*delIn)... 
                                 /(obj.liquidity_curr/obj.sqrtPrice_curr + delIn);
                else
                    delta_out = (obj.liquidity_curr/obj.sqrtPrice_curr*delIn)... 
                                /(obj.liquidity_curr*obj.sqrtPrice_curr + delIn);
                end
            else
                delta_out = 0;
            end
        end


        % -------------------------------------------------- %
        function[eta] = computeEta(obj,zeroForOne,delta_in,sqrtPriceFinal)
            if delta_in>0
                if zeroForOne                
                    sqrtPriceMP = 1/obj.sqrtPrice_curr;
                    sqrtPriceFinalMP = 1/sqrtPriceFinal;
                    sqrtPriceEdgeMP = 1/obj.tickToSqrtPrice(obj.tickMap(obj.i_curr).nextTick);
                else 
                    sqrtPriceMP = obj.sqrtPrice_curr;
                    sqrtPriceFinalMP = sqrtPriceFinal;
                    sqrtPriceEdgeMP = obj.tickToSqrtPrice(obj.i_curr);
                end
                b = sqrtPriceMP-sqrtPriceEdgeMP + delta_in/obj.liquidity_curr;
                eta = b/(sqrtPriceFinalMP-sqrtPriceEdgeMP); 
            else
                eta = 1;
            end
        end
        

        % -------------------------------------------------- %
        function updateReserves(obj,zeroForOne,amount_in,amount_out)
            if zeroForOne
                obj.reserves0 = obj.reserves0 + amount_in;
		        obj.reserves1 = obj.reserves1 - amount_out;
            else
                obj.reserves0 = obj.reserves0 - amount_out;
                obj.reserves1 = obj.reserves1 + amount_in;
            end		     
        end


        % -------------------------------------------------- %
        function updateLiquidityAtCrossing(obj,zeroForOne)
            if zeroForOne
                obj.liquidity_curr = obj.liquidity_curr - obj.tickMap(obj.i_curr).liquidityNet;
            else
                i_next = obj.tickMap(obj.i_curr).nextTick;                
                obj.liquidity_curr = obj.liquidity_curr + obj.tickMap(i_next).liquidityNet;
            end  
        end


        % -------------------------------------------------- %
        function updateLiquidityCurrAndNet(obj,eta)            
            S = obj.tickMap(obj.i_curr);
            S.liquidityNet = S.liquidityNet + (eta-1)*obj.liquidity_curr;
            obj.tickMap(obj.i_curr) = S;
            i_next = obj.tickMap(obj.i_curr).nextTick;
            S = obj.tickMap(i_next);
            S.liquidityNet = S.liquidityNet - (eta-1)*obj.liquidity_curr;
            obj.tickMap(i_next) = S;
            obj.liquidity_curr = eta*obj.liquidity_curr;
        end


        % -------------------------------------------------- %
        function updateAccumulator(obj,eta)  
            S = obj.tickMap(obj.i_curr);
            S.accumulator = S.accumulator*eta;
            obj.tickMap(obj.i_curr) = S;
        end


        % -------------------------------------------------- %
        function[amountPaidOut,refund] = swap(obj,zeroForOne,amountPaidIn,sqrtPriceLim)
         
            amountPaidOut = 0;
	        amountRemaining = amountPaidIn;
            refund = 0;

            S = obj.tickMap(obj.i_curr);
            if (zeroForOne && S.isLowerEdge)||(~zeroForOne && S.isUpperEdge)
                refund = amountRemaining;
                amountPaidOut = 0;
                amountRemaining = 0;
            end

            while amountRemaining > 0 
              
                sqrtPriceEdge = obj.getSqrtPriceEdge(zeroForOne);
		        possible_delta_in = amountRemaining;
                sqrtPriceTarget = obj.getSqrtPriceTargetAlt(zeroForOne,possible_delta_in);            
                
                if obj.printStuff 
                    fprintf('liquidity_curr=%g\n',obj.liquidity_curr)
                    fprintf('i_curr=%g (price %g)\n',obj.i_curr,obj.tickToSqrtPrice(obj.i_curr)^2)
                    fprintf('price_curr=%g\nedge=%g\ntarget=%g\n',obj.sqrtPrice_curr^2,sqrtPriceEdge^2,sqrtPriceTarget^2)
                end

                if zeroForOne
                    targetQuantity = 1/sqrtPriceTarget;
                    edgeQuantity = 1/sqrtPriceEdge;
                    limQuantity = min(1/sqrtPriceLim,1/obj.sqrtPriceMin);
                    if limQuantity < 1/obj.sqrtPrice_curr
                        limQuantity = 1/obj.sqrtPriceMin;
                    end
                else
                    targetQuantity = sqrtPriceTarget;
                    edgeQuantity = sqrtPriceEdge;
                    limQuantity = min(sqrtPriceLim,obj.sqrtPriceMax);
                    if limQuantity < obj.sqrtPrice_curr
                        limQuantity = obj.sqrtPriceMax;
                    end
                end               

                if targetQuantity < edgeQuantity
   
                    if targetQuantity <= limQuantity

                        % stop_in at price target
                        action = 'stop_in';
                        delta_in = possible_delta_in;
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceTarget,action);                    
                        amountRemaining  = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;
                    
                    else

                        % stop_in at price limit
                        action = 'stop_in';
                        delta_in = obj.getDeltaInAlt(zeroForOne,sqrtPriceLim,0);
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceLim,action); 
                        amountRemaining  = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;
                        refund = amountRemaining;
                        amountRemaining = 0;
                        
                    end
                                                    
                elseif targetQuantity > edgeQuantity

                    if edgeQuantity < limQuantity
                        
                        % do crossing at price edge
                        action = 'crossing';
                        delta_in = obj.getDeltaInAlt(zeroForOne,sqrtPriceEdge,1);
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceEdge,action);
                        amountRemaining = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;

                    elseif edgeQuantity > limQuantity

                        % stop_in at price limit
                        action = 'stop_in';
                        delta_in = obj.getDeltaInAlt(zeroForOne,sqrtPriceLim,0);
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceLim,action);
                        amountRemaining = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;
                        refund = amountRemaining;
                        amountRemaining = 0;

                    else

                        % stop_on at price limit
                        action = 'stop_on';
                        delta_in = obj.getDeltaInAlt(zeroForOne,sqrtPriceEdge,1);
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceEdge,action);
                        amountRemaining = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;
                        refund = amountRemaining;
                        amountRemaining = 0;
                        
                    end

                else % targetQuantiy = edgeQuantity

                    if targetQuantity <= limQuantity

                        % stop_on at price edge
                        delta_in = obj.getDeltaInAlt(zeroForOne,sqrtPriceEdge,1);
                        if delta_in>0
                            action = 'stop_on';
                        else
                            action = 'crossing';
                        end
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceEdge,action);                        
                        amountRemaining = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;

                    else % targetQuantiy > limQuantity

                        % stop_in at price lim
                        action = 'stop_in';
                        delta_in = obj.getDeltaInAlt(zeroForOne,sqrtPriceLim,0);
                        [amount_to_take,delta_out] = obj.swapStep(zeroForOne,delta_in,sqrtPriceLim,action);
                        amountRemaining = amountRemaining - amount_to_take;
			            amountPaidOut = amountPaidOut + delta_out;
                        refund = amountRemaining;
                        amountRemaining = 0;
                    
                    end     
                                               
                end
                                

            end
            if obj.printStuff
                fprintf('liquidity_curr=%g\n',obj.liquidity_curr)
                fprintf('i_curr=%g (price %g), price_curr=%g\n',...
                        obj.i_curr,obj.tickToSqrtPrice(obj.i_curr)^2,obj.sqrtPrice_curr^2)		        
            end


        end


        % -------------------------------------------------- %
        function[amount_to_take,delta_out] = swapStep(obj,zeroForOne,delta_in,sqrtPriceFinal,action)
            
            amount_to_take = delta_in;
            delta_out = obj.convertDeltasAlt(zeroForOne,delta_in);
            eta = obj.computeEta(zeroForOne,delta_in,sqrtPriceFinal);
            obj.updateLiquidityCurrAndNet(eta);
            obj.updateAccumulator(eta);            
	        obj.updateReserves(zeroForOne,delta_in,delta_out); 
            obj.sqrtPrice_curr = sqrtPriceFinal;

            if obj.plotJourney
                figure(1)
                fac = log(1.0001);
                clf
                ax = [-2.5/fac,2.5/fac,0,1000];
                obj.plotLiquidityDistribution_atSwap(obj.sqrtPrice_curr,obj.i_curr,obj.liquidity_curr,ax)
            end

            if strcmp('crossing',action)
                if zeroForOne
			        obj.updateLiquidityAtCrossing(zeroForOne);                            
                    obj.i_curr = obj.tickMap(obj.i_curr).prevTick;
                else
                    obj.updateLiquidityAtCrossing(zeroForOne);					        
                    obj.i_curr = obj.tickMap(obj.i_curr).nextTick;
                end
                if obj.printStuff
                    fprintf('--> crossing tick into i=%g (price %g)\n',obj.i_curr,obj.tickToSqrtPrice(obj.i_curr)^2)
                end
            elseif strcmp('stop_on',action)
                if ~zeroForOne                    
                    obj.updateLiquidityAtCrossing(zeroForOne);	
                    obj.i_curr = obj.tickMap(obj.i_curr).nextTick;
                end
                if obj.printStuff
                    fprintf('--> stopping ON i=%g (price %g)\n',obj.i_curr,obj.tickToSqrtPrice(obj.i_curr)^2)
                end
            else
                if obj.printStuff
                    fprintf('--> stopping IN i=%g (price %g)\n',obj.i_curr,obj.tickToSqrtPrice(obj.i_curr)^2)
                end
            end
           
        end 



        % -------------------------------------------------- %
        function[token0,token1] = addLP(obj,userPosition)                        
            tick_lower = userPosition(1);
            tick_upper = userPosition(2);
            liquidity = userPosition(3);
            obj.addSomeLiqToTick(tick_lower,liquidity,1);
            obj.addSomeLiqToTick(tick_upper,liquidity,0);
            ID = userPosition(4);
            obj.userStampMap(ID) = [tick_lower,obj.tickMap(tick_lower).accumulator];
            tick = obj.tickMap(tick_lower).nextTick;
            while tick<tick_upper
                obj.userStampMap(ID) = [obj.userStampMap(ID);tick,obj.tickMap(tick).accumulator];
                tick = obj.tickMap(tick).nextTick;
            end
            sqrtPa = obj.tickToSqrtPrice(userPosition(1));
            sqrtPb = obj.tickToSqrtPrice(userPosition(2));
            [token0,token1] = obj.convertPosToTokens(liquidity,sqrtPa,sqrtPb);
            i_currPrice = obj.sqrtPriceToTick(obj.sqrtPrice_curr);
            i_curr_new = obj.i_curr;
            if (obj.i_curr<tick_lower)&&(tick_lower<=i_currPrice)
                i_curr_new = tick_lower;
            end
            if (obj.i_curr<tick_upper)&&(tick_upper<=i_currPrice)
                i_curr_new = tick_upper;
            end
            obj.i_curr = i_curr_new;
            if (tick_lower<=obj.i_curr)&&(obj.i_curr<tick_upper)
                obj.liquidity_curr = obj.liquidity_curr + liquidity;
            end           
            obj.userPositions = [obj.userPositions; userPosition];
            obj.reserves0 = obj.reserves0 + token0;
		    obj.reserves1 = obj.reserves1 + token1;   
            % update who is at the lower edge
            lowerEdge = obj.tickMap(obj.minTick).nextTick;
            S_lowerEdge = obj.tickMap(lowerEdge);
            S_lowerEdge.isLowerEdge = 1;
            obj.tickMap(lowerEdge) = S_lowerEdge;
            notLower = obj.tickMap(lowerEdge).nextTick;
            S_notLower = obj.tickMap(notLower);
            S_notLower.isLowerEdge = 0;
            obj.tickMap(notLower) = S_notLower;
            % update who is at the upper edge
            upperEdge = obj.tickMap(obj.maxTick).prevTick;
            S_upperEdge = obj.tickMap(upperEdge);
            S_upperEdge.isUpperEdge = 1;
            obj.tickMap(upperEdge) = S_upperEdge;
            notUpper = obj.tickMap(upperEdge).prevTick;
            S_notUpper = obj.tickMap(notUpper);
            S_notUpper.isUpperEdge = 0;
            obj.tickMap(notUpper) = S_notUpper;
            % and the min/max prices
            obj.sqrtPriceMin = min(obj.sqrtPriceMin,obj.tickToSqrtPrice(tick_lower));
            obj.sqrtPriceMax = max(obj.sqrtPriceMax,obj.tickToSqrtPrice(tick_upper));
        end


        % -------------------------------------------------- %
        function addSomeLiqToTick(obj,tick,liquidity,isLower)            
            if isLower
                sgn = +1;
            else
                sgn = -1;
            end
            % if already active tick, just update liquidity stuff
            if isKey(obj.tickMap,tick)
               S = obj.tickMap(tick);
               S.liquidityNet = S.liquidityNet + sgn*liquidity;
               S.liquidityGross = S.liquidityGross + liquidity;
               obj.tickMap(tick) = S;
            else % otherwise, construct whole new struct for tick               
               S = struct();
               S.liquidityNet = sgn*liquidity;
               S.liquidityGross = liquidity; 
               % find 'prevTick'
               if tick>obj.minTick
                   S.isLowerEdge = 0;
                   prevTick = obj.travelLinkedList(tick,1);
                   S.prevTick = prevTick;
                   sPrevTick = obj.tickMap(prevTick);
                   sPrevTick.nextTick = tick;
                   obj.tickMap(prevTick) = sPrevTick;
                   S.accumulator = sPrevTick.accumulator;
               else
                   S.isLowerEdge = 1;
                   S.accumulator = 1;
               end
               % find 'nextTick'
               if tick<obj.maxTick
                   S.isUpperEdge = 0;
                   nextTick = obj.travelLinkedList(tick,0);
                   S.nextTick = nextTick;
                   sNextGuy = obj.tickMap(nextTick);
                   sNextGuy.prevTick = tick;
                   obj.tickMap(nextTick) = sNextGuy;
               else
                   S.isUpperEdge = 1;
               end               
               obj.tickMap(tick) = S;
               obj.activeTicks = sort([obj.activeTicks;tick]);
               obj.numActiveTicks = obj.numActiveTicks + 1;
            end         
        end      


        % -------------------------------------------------- %
        function[ticky] = travelLinkedList(obj,tick,findPrev)
            if findPrev
                ticky = obj.minTick;
                s = obj.tickMap(ticky);                
                while s.nextTick<tick
                    ticky = s.nextTick;
                    s = obj.tickMap(ticky);
                end
            else
                ticky = obj.maxTick;                
                s = obj.tickMap(ticky);
                while s.prevTick>tick
                    ticky = s.prevTick;
                    s = obj.tickMap(ticky);
                end
            end
        end


         % -------------------------------------------------- %
        function[token0,token1] = removeLP(obj,userIdx)                        
            tick_lower = obj.userPositions(userIdx,1);
            tick_upper = obj.userPositions(userIdx,2);
            liquidity = obj.userPositions(userIdx,3);
            ID = obj.userPositions(userIdx,4);
            [token0,token1] = obj.computeTokensOwned(ID);
            obj.reserves0 = obj.reserves0 - token0;
		    obj.reserves1 = obj.reserves1 - token1;
            % update liquidityGross at lower tick
            S_lower = obj.tickMap(tick_lower);
            S_lower.liquidityGross = S_lower.liquidityGross-liquidity;
            obj.tickMap(tick_lower) = S_lower;
            % update liquidityGross at upper tick
            S_upper = obj.tickMap(tick_upper);
            S_upper.liquidityGross = S_upper.liquidityGross-liquidity;
            obj.tickMap(tick_upper) = S_upper;
            % go through and remove liquidity from ticks in between
            tick = tick_lower;
            while tick<tick_upper  
                alpha = obj.tickMap(tick).accumulator;
                list = obj.userStampMap(ID);
                ind = find(list(:,1)==tick);
                if ~isempty(ind)
                    alpha_tilde = list(ind,2);                    
                end
                L = alpha/alpha_tilde*liquidity;
                S = obj.tickMap(tick);
                S.liquidityNet = S.liquidityNet - L;
                obj.tickMap(tick) = S;
                nextTick = S.nextTick;
                S_next = obj.tickMap(nextTick);
                S_next.liquidityNet = S_next.liquidityNet + L;
                obj.tickMap(nextTick) = S_next;
                if tick==obj.i_curr
                    obj.liquidity_curr = obj.liquidity_curr - L;
                end
                tick = nextTick;                  
            end
            % prune flat tick crossings with no liquidityGross
            tick = tick_upper;
            while tick>=tick_lower
                prevTick = obj.tickMap(tick).prevTick;
                S = obj.tickMap(tick);
                if (S.liquidityGross==0)&&(S.liquidityNet==0)
                    %fprintf('we would flattened\n')
                    obj.removeSomeTickFromMap(tick)
                end
                tick = prevTick;
            end           
            obj.userPositions = obj.remove2(obj.userPositions,userIdx);
        end



        % -------------------------------------------------- %
        function removeSomeTickFromMap(obj,tick)                        
            S = obj.tickMap(tick);
            prevTick = S.prevTick;
            nextTick = S.nextTick;
            % replace tick_curr if necessary
            if obj.i_curr==tick
                obj.i_curr = prevTick;
            end
            % link from prevTick
            S_prev = obj.tickMap(prevTick);
            S_prev.nextTick = nextTick;
            if S.isUpperEdge
                S_prev.isUpperEdge = 1;
            end
            obj.tickMap(prevTick) = S_prev;           
            % link from nextTick
            S_next = obj.tickMap(nextTick);                
            S_next.prevTick = prevTick;
            if S.isLowerEdge
                S_next.isLowerEdge = 1;
            end
            obj.tickMap(nextTick) = S_next;
            % remove tick
            remove(obj.tickMap,tick);
            k = find(obj.activeTicks==tick);                
            obj.activeTicks = obj.remove(obj.activeTicks,k);
            obj.numActiveTicks = obj.numActiveTicks - 1;
        end


       
        % -------------------------------------------------- %
        function[X,Y] = computeTokensOwned(obj,ID)
            X = 0;
            Y = 0;
            ind = find(obj.userPositions(:,4)==ID);
            tick_lower = obj.userPositions(ind,1);
            tick_higher = obj.userPositions(ind,2);
            liquidity = obj.userPositions(ind,3);
            tick = tick_lower;            
            while tick<tick_higher
                nextTick = obj.tickMap(tick).nextTick;
                pi = obj.tickToSqrtPrice(tick);
                pi1 = obj.tickToSqrtPrice(nextTick);
                p = obj.sqrtPrice_curr;
                pbx = obj.box(p,pi,pi1);
                alpha = obj.tickMap(tick).accumulator;
                list = obj.userStampMap(ID);
                ind = find(list(:,1)==tick);
                if ~isempty(ind)
                    alpha_tilde = list(ind,2);                
                end
                L = alpha/alpha_tilde*liquidity;
                X = X + L*(1/pbx-1/pi1);
                Y = Y + L*(pbx - pi);
                tick = nextTick;
            end

        end


        % -------------------------------------------------- %
        function[new_array] = insert(obj,array,value,idx)
            % array must be column vector
            new_array = [array(1:(idx-1));value;array(idx:end)];
        end


        % -------------------------------------------------- %
        function[new_array] = remove(obj,array,idx)
            % array must be column vector
            new_array = [array(1:(idx-1));array((idx+1):end)];
        end


        % -------------------------------------------------- %
        function[new_array] = remove2(obj,array,idx)
            % array must be column vector of row vectors
            new_array = [array(1:(idx-1),:);array((idx+1):end,:)];
        end

        

        % -------------------------------------------------- %
        function modifyLiquidityAtTick(obj,userIdx,deltaLiquidity)
            tick_lower = obj.userPositions(userIdx,1);            
            S_lower = obj.tickMap(tick_lower);
            S_lower.liquidityNet = S_lower.liquidityNet + deltaLiquidity;
            S_lower.liquidityGross = S_lower.liquidityGross + deltaLiquidity;
            obj.tickMap(tick_lower) = S_lower;
            tick_upper = obj.userPositions(userIdx,2);
            S_upper = obj.tickMap(tick_upper);
            S_upper.liquidityNet = S_upper.liquidityNet - deltaLiquidity;
            S_upper.liquidityGross = S_upper.liquidityGross + deltaLiquidity;
            obj.tickMap(tick_upper) = S_upper;
        end


        % -------------------------------------------------- %
        function[token0,token1] =  modifyPosition(obj,userIdx,deltaLiquidity)                      
            sqrtPa = obj.tickToSqrtPrice(obj.userPositions(userIdx,1));
            sqrtPb = obj.tickToSqrtPrice(obj.userPositions(userIdx,2));
            if obj.sqrtPrice_curr < sqrtPa
                sqrtPriceBox = sqrtPa;
            elseif obj.sqrtPrice_curr > sqrtPb
                sqrtPriceBox = sqrtPb;
            else
                sqrtPriceBox = obj.sqrtPrice_curr;
                obj.liquidity_curr = obj.liquidity_curr + deltaLiquidity;
            end
            token0 = deltaLiquidity*(1/sqrtPriceBox - 1/sqrtPb);
            token1 = deltaLiquidity*(sqrtPriceBox - sqrtPa);
            obj.modifyLiquidityAtTick(userIdx,deltaLiquidity)
            obj.userPositions(userIdx,3) = obj.userPositions(userIdx,3) + deltaLiquidity;
            obj.reserves0 = obj.reserves0 + token0;
		    obj.reserves1 = obj.reserves1 + token1;
        end



        % -------------------- CHECK MATH FUNCTIONS  ------------------ %

        % ------------------------------------------------- %
        function viewTickMap(obj)
            for k=1:length(obj.activeTicks)
                obj.tickMap(obj.activeTicks(k))
            end
        end


        % ------------------------------------------------- %
        function[t_box] = box(obj,t,a,b)
            if t<a
                t_box = a;
            elseif t>b
                t_box = b;
            else
                t_box = t;
            end
        end
        

        % ------------------------------------------------ %
        function[token0,token1] = computeReserves(obj)
            token0 = 0;
            token1 = 0;
            for n=1:length(obj.userPositions(:,1))
                ID = obj.userPositions(n,4);
                [token0_n,token1_n] = obj.computeTokensOwned(ID);
                token0 = token0 + token0_n;
                token1 = token1 + token1_n;
            end
        end


        % ------------------------------------------------ %
        function plotLiquidityDistribution(obj,ax)            
            Ls = zeros(obj.numActiveTicks);
            tick = min(obj.activeTicks);
            for k=1:(obj.numActiveTicks-1)
                S = obj.tickMap(tick);
                Ls(k) = S.liquidityNet;
                if tick<obj.maxTick
                    tick = S.nextTick;
                end
            end
            Ls = cumsum(Ls);
            prices = zeros(obj.numActiveTicks,1);
            for k=1:obj.numActiveTicks
                prices(k) = (obj.tickToSqrtPrice(obj.activeTicks(k)))^2;
            end
            hold on
            fac=log(1.0001);
            for k=1:(obj.numActiveTicks-1)
                p1 = prices(k);
                p2 = prices(k+1);
                L = Ls(k);
                xpnts = [p1,p1,p2,p2];
                ypnts = [0,L,L,0];
                f=fill(log(xpnts)/fac,ypnts,'b');f.FaceAlpha=0.3;
            end
            hold off
            axis(ax)
            xlabel('log(prices)','fontsize',18)
            ylabel('liquidity scale','fontsize',18)
        end

        
        % ------------------------------------------------ %
        function plotLiquidityDistribution_atSwap(obj,rp_curr,i_curr,L_curr,ax)
            Ls = zeros(obj.numActiveTicks);
            %tick = obj.minTick;
            tick = min(obj.activeTicks);
            for k=1:(obj.numActiveTicks-1)
                S = obj.tickMap(tick);
                Ls(k) = S.liquidityNet;
                if tick<max(obj.activeTicks) %obj.maxTick
                    tick = S.nextTick;
                end
            end
            Ls = cumsum(Ls);
            prices = zeros(obj.numActiveTicks,1);
            for k=1:obj.numActiveTicks
                prices(k) = (obj.tickToSqrtPrice(obj.activeTicks(k)))^2;
            end            
            hold on
            fac=log(1.0001);
            for k=1:(obj.numActiveTicks-1)
                p1 = prices(k);
                p2 = prices(k+1);
                L = Ls(k);
                xpnts = [p1,p1,p2,p2];
                ypnts = [0,L,L,0];
                f=fill(log(xpnts)/fac,ypnts,'b');f.FaceAlpha=0.3;
            end
            hold off
            rpi = obj.tickToSqrtPrice(i_curr);
            rpi1 = obj.tickToSqrtPrice(obj.tickMap(i_curr).nextTick);            
            box_curr_x = [rpi^2,rpi1^2,rpi1^2,rpi^2];
            box_curr_y = [0,0,L_curr,L_curr];
            hold on
            f=fill(log(box_curr_x)/fac,box_curr_y,'r');f.FaceAlpha=0.4;
            scatter(log(rp_curr^2)/fac,L_curr,80,'filled','k')
            hold off
            axis(ax)
            xlabel('log(prices)','fontsize',16)
            ylabel('liquidity scale','fontsize',16)
        end



        % -------------------------------------------------- %
        function[token0,token1] = findSwapDeltas(obj,sqrtP1,sqrtP2)
            token0 = 0;
            token1 = 0;
            for n=1:length(obj.userPositions(:,1))
                sqrtPa = obj.tickToSqrtPrice(obj.userPositions(n,1));
                sqrtPb = obj.tickToSqrtPrice(obj.userPositions(n,2));
                L = obj.userPositions(n,3);
                sqrtP1_box = obj.box(sqrtP1,sqrtPa,sqrtPb);
                sqrtP2_box = obj.box(sqrtP2,sqrtPa,sqrtPb);
                token0 = token0 + L*(1/sqrtP2_box-1/sqrtP1_box);
                token1 = token1 + L*(sqrtP2_box - sqrtP1_box);
            end
        end



    end

    %%%%%%%%%%%%%%%%%%%%%%%%%% END METHODS %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%


end

